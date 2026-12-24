import { socket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { CollaborationPacket, GroupDevice } from '../model/DeviceCollaboration';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { LanCollaborationCrypto, validDeviceKey } from './LanCollaborationCrypto';
import { CollaborationLink } from './CollaborationSessions';
import { pairingPin } from './PairingInvitation';

interface Greeting { version: number; key: string; nonce: string; }
export interface ChannelDelegate {
  authorize(channel: CollaborationChannel, packet: CollaborationPacket): Promise<string | undefined>;
  opened(channel: CollaborationChannel): void;
  received(channel: CollaborationChannel, packet: CollaborationPacket): void;
  closed(channel: CollaborationChannel, error?: Error): void;
}
export const COLLABORATION_PORT = 42831;
const PAIRING_CONFIRMATION_MS: number = 90000;

export class CollaborationChannel implements CollaborationLink {
  key: string = '';
  pin: string = '';
  active: boolean = false;
  pagedCatalog: boolean = false;
  closed: boolean = false;
  readonly outgoing: boolean;
  readonly expected: string;
  private local: GroupDevice;
  private identity: cryptoFramework.KeyPair;
  private delegate: ChannelDelegate;
  private channel: socket.TCPSocket | socket.TCPSocketConnection;
  private group: string;
  private ticket: string;
  private cipher: LanCollaborationCrypto = new LanCollaborationCrypto();
  private nonce: string = util.generateRandomUUID();
  private transcript: string = '';
  private tx: number = 0;
  private rx: number = 0;
  private readonly decoder: util.TextDecoder = new util.TextDecoder('utf-8', { fatal: true });
  private fragments: string[] = [];
  private queued: number = 0;
  private reading: Promise<void> = Promise.resolve();
  private writing: Promise<void> = Promise.resolve();
  private timeout: number;
  private authRejected: boolean = false;
  private heartbeat: number = -1;
  private lastReceived: number = Date.now();
  private probePending: boolean = false;
  private greetingSent: Promise<void>;
  private greetingReady: () => void = () => {};

  constructor(channel: socket.TCPSocket | socket.TCPSocketConnection, identity: cryptoFramework.KeyPair,
    local: GroupDevice, group: string, delegate: ChannelDelegate, expected: string = '', ticket: string = '') {
    this.channel = channel; this.local = local; this.identity = identity; this.group = group; this.delegate = delegate;
    this.expected = expected; this.outgoing = !!expected; this.ticket = ticket;
    this.greetingSent = new Promise<void>((resolve) => { this.greetingReady = resolve; });
    this.timeout = setTimeout(() => this.close(new Error('Device handshake timed out')), 12000);
    channel.on('message', info => {
      try { this.read(info.message); } catch (error) { this.close(error as Error); }
    });
    channel.on('close', () => this.close());
    channel.on('error', error => this.close(new Error('Device socket error ' + error.code)));
  }
  waitForPairingConfirmation(): void {
    clearTimeout(this.timeout);
    this.timeout = setTimeout(() => this.close(new Error(t('等待配对确认超时，请重新扫码。'))), PAIRING_CONFIRMATION_MS);
  }
  async start(): Promise<void> {
    const greeting: Greeting = { version: 2, key: this.local.key, nonce: this.nonce };
    await this.channel.send({ data: JSON.stringify(greeting) + '\n' });
    this.greetingReady();
  }
  private read(data: ArrayBuffer): void {
    if (this.closed) { return; }
    // Wire records are ASCII (public keys, nonces and Base64 ciphertext).
    const text = this.decoder.decodeToString(new Uint8Array(data));
    this.queued += text.length;
    if (this.queued > 12 * 1024 * 1024) { throw new Error('Device receive queue full'); }
    // A large catalog can arrive in thousands of pieces. Scan each piece once and join only complete records.
    let start = 0;
    for (let end = text.indexOf('\n'); end >= 0; end = text.indexOf('\n', start)) {
      let line = text.slice(start, end);
      if (this.fragments.length) {
        this.fragments.push(line);
        line = this.fragments.join('');
        this.fragments = [];
      }
      start = end + 1;
      this.reading = this.reading.then(async () => {
        this.queued -= line.length + 1;
        if (!this.closed) { await this.accept(line); }
      }).catch((error: Error) => this.close(error));
    }
    if (start < text.length) { this.fragments.push(text.slice(start)); }
  }
  private async accept(line: string): Promise<void> {
    if (!this.transcript) {
      if (line.length > 512) { throw new Error('Oversized device greeting'); }
      const hello = JSON.parse(line) as Greeting;
      if (hello.version !== 2 || !validDeviceKey(hello.key) || !/^[a-f0-9-]{36}$/.test(hello.nonce) ||
        hello.key === this.local.key) { throw new Error('Device identity mismatch'); }
      const pin = await pairingPin(hello.key);
      if (this.closed) { return; }
      if (this.expected && this.expected !== hello.key && this.expected !== pin) { throw new Error('Device identity mismatch'); }
      this.key = hello.key;
      this.pin = pin;
      const local = this.local.key + ':' + this.nonce;
      const remote = hello.key + ':' + hello.nonce;
      this.transcript = this.outgoing ? local + ':' + remote : remote + ':' + local;
      await this.cipher.initialize(this.identity, this.key, this.transcript);
      await this.greetingSent;
      if (this.outgoing && !this.closed) {
        if (this.ticket) { this.waitForPairingConfirmation(); }
        await this.send({ version: 2, kind: 'auth', group: this.group, member: this.local, ticket: this.ticket, pagedCatalog: true });
      }
      return;
    }
    const packet = await this.cipher.decrypt(line, this.transcript, this.outgoing ? 'server' : 'client', this.rx++);
    if (this.closed) { return; }
    this.lastReceived = Date.now();
    if (!this.active) {
      if (this.authRejected) { throw new Error('Device authentication already rejected'); }
      if (this.outgoing && this.ticket && packet.kind === 'auth' && typeof packet.error === 'string') {
        throw new Error(packet.error);
      }
      if (packet.kind !== 'auth' || packet.member?.key !== this.key) { throw new Error('Device authentication required'); }
      const rejection = await this.delegate.authorize(this, packet);
      if (this.closed) { return; }
      if (rejection) {
        this.authRejected = true;
        clearTimeout(this.timeout);
        this.timeout = setTimeout(() => this.close(), 3000);
        await this.send({ version: 2, kind: 'auth', error: rejection });
        return;
      }
      if (!this.outgoing) { await this.send({ version: 2, kind: 'auth', group: packet.group, member: this.local, pagedCatalog: true }); }
      if (!this.closed) {
        this.pagedCatalog = packet.pagedCatalog === true;
        this.active = true; clearTimeout(this.timeout);
        this.heartbeat = setInterval(() => this.probe(), 10000);
        this.delegate.opened(this);
      }
    } else if (packet.kind === 'ping') { await this.send({ version: 2, kind: 'pong' }); }
    else if (packet.kind === 'pong') { this.probePending = false; }
    else { this.delegate.received(this, packet); }
  }
  private probe(): void {
    const idle = Date.now() - this.lastReceived;
    if (idle >= 35000) { this.close(new Error('Device heartbeat timed out')); return; }
    if (idle >= 10000 && !this.probePending) {
      this.probePending = true;
      this.send({ version: 2, kind: 'ping' }).catch((error: Error) => this.close(error));
    }
  }
  send(packet: CollaborationPacket): Promise<void> {
    // Freeze the record now: the producer can advance a snapshot while encryption is pending.
    const value = JSON.stringify(packet);
    const sent = this.writing.then(async () => {
      if (this.closed) { throw new Error('Device disconnected'); }
      const line = await this.cipher.encrypt(value, this.transcript, this.outgoing ? 'client' : 'server', this.tx++);
      if (!this.closed) { await this.channel.send({ data: line }); }
    });
    this.writing = sent.catch((error: Error) => this.close(error));
    return sent;
  }
  close(error?: Error): void {
    if (this.closed) { return; }
    this.closed = true; clearTimeout(this.timeout); clearInterval(this.heartbeat); this.greetingReady(); this.cipher.dispose(); this.fragments = [];
    this.channel.close().catch((failure: Error) => Diagnostics.log('warn', 'collaboration', 'socket_close_failed', {}, failure));
    this.delegate.closed(this, error);
  }
}
