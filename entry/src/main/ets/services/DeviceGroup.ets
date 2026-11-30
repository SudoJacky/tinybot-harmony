import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { preferences } from '@kit.ArkData';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { connection, mdns, socket } from '@kit.NetworkKit';
import { GroupDevice, CollaborationPacket } from '../model/DeviceCollaboration';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { CredentialStore } from './CredentialStore';
import { ChannelDelegate, CollaborationChannel, COLLABORATION_PORT, validDeviceKey } from './CollaborationChannel';
import { CollaborationSessions } from './CollaborationSessions';
import { LanCollaborationCrypto, privateLanAddress } from './LanCollaborationCrypto';

interface StoredIdentity { pub: string; priv: string; }
interface Membership { group: string; peers: GroupDevice[]; blocked: string[]; }
interface Invitation { group: string; device: GroupDevice; ticket: string; }
const SERVICE = '_tinybot._tcp';
const ALIAS = 'tinybot-device-identity-v2';
const PREFIX = 'tinybot-device:2:';

function advertisedName(key: string): string { return 'tb-' + key.replace(/[^a-zA-Z0-9]/g, '').slice(-32); }
function checkMember(member: GroupDevice): void {
  if (!member || !validDeviceKey(member.key) || typeof member.name !== 'string' || !member.name.trim() ||
    member.name.length > 100 || (member.address !== '' && !privateLanAddress(member.address))) { throw new Error('Invalid group member'); }
}
function publicMember(member: GroupDevice): GroupDevice { return { key: member.key, name: member.name, address: member.address }; }

@Observed
export class DeviceGroup implements ChannelDelegate {
  sessions: CollaborationSessions = new CollaborationSessions(() => util.generateRandomUUID());
  enabled: boolean = false;
  busy: boolean = false;
  invitation: string = '';
  peers: GroupDevice[] = [];
  online: string[] = [];
  error: string = '';
  address: string = '';
  private context?: common.UIAbilityContext;
  private store?: preferences.Preferences;
  private local?: GroupDevice;
  private identity?: cryptoFramework.KeyPair;
  private group: string = '';
  private blocked: string[] = [];
  private ticket: string = '';
  private expiresAt: number = 0;
  private expiry: number = -1;
  private generation: number = 0;
  private server?: socket.TCPSocketServer;
  private discovery?: mdns.DiscoveryService;
  private registered?: mdns.LocalServiceInfo;
  private refreshing: boolean = false;
  private reconnect: number = -1;
  private channels: Set<CollaborationChannel> = new Set();
  private links: Map<string, CollaborationChannel> = new Map();
  private dialing: Set<string> = new Set();
  private joining?: Invitation;
  private found: Map<string, string> = new Map();

  get listenPort(): number { return COLLABORATION_PORT; }
  initialize(context: common.UIAbilityContext): void { this.context = context; }
  private remember(group: string, peers: GroupDevice[], blocked: string[] = this.blocked): void {
    const record: Membership = { group, peers, blocked };
    this.store!.putSync('membership', JSON.stringify(record)); this.store!.flushSync();
    this.group = group; this.peers = peers; this.blocked = blocked;
  }
  private async loadIdentity(): Promise<cryptoFramework.KeyPair> {
    const vault = new CredentialStore(); const base64 = new util.Base64Helper();
    const generator = cryptoFramework.createAsyKeyGenerator('ECC256');
    const saved = await vault.readOptional(ALIAS);
    if (saved) {
      const identity = JSON.parse(saved) as StoredIdentity;
      return generator.convertKey({ data: base64.decodeSync(identity.pub) }, { data: base64.decodeSync(identity.priv) });
    }
    const pair = await generator.generateKeyPair();
    const identity: StoredIdentity = { pub: base64.encodeToStringSync(pair.pubKey.getEncoded().data),
      priv: base64.encodeToStringSync(pair.priKey.getEncoded().data) };
    await vault.write(ALIAS, JSON.stringify(identity));
    return pair;
  }
  async enable(): Promise<void> {
    if (this.enabled || this.busy || !this.context) { return; }
    const generation = ++this.generation; this.busy = true; this.error = '';
    try {
      const context = this.context;
      this.store = preferences.getPreferencesSync(context, { name: 'tinybot-device-group-v2' });
      const saved = JSON.parse(this.store.getSync('membership', '{"group":"","peers":[],"blocked":[]}') as string) as Membership;
      saved.peers.forEach(checkMember); this.group = saved.group; this.peers = saved.peers; this.blocked = saved.blocked;
      const identity = await this.loadIdentity();
      if (generation !== this.generation) { identity.priKey.clearMem(); return; }
      this.identity = identity;
      const key = new util.Base64Helper().encodeToStringSync(identity.pubKey.getEncoded().data);
      this.local = { key, name: deviceInfo.marketName || deviceInfo.productModel || deviceInfo.deviceType, address: '' };
      await this.refreshNetwork(generation);
      if (generation !== this.generation) { return; }
      this.enabled = true;
      this.reconnect = setInterval(() => {
        this.refreshNetwork(generation).catch((error: Error) => this.fail('network_failed', error));
        this.connectMembers();
      }, 5000);
      this.connectMembers();
    } catch (error) { if (generation === this.generation) { this.disable(); this.fail('enable_failed', error as Error); } }
    finally { if (generation === this.generation) { this.busy = false; } }
  }
  private async refreshNetwork(generation: number): Promise<void> {
    if (this.refreshing || generation !== this.generation) { return; }
    this.refreshing = true;
    try {
      const net = await connection.getDefaultNet();
      let address = '';
      if (net.netId > 0) {
        const caps = await connection.getNetCapabilities(net);
        if (caps.bearerTypes.includes(connection.NetBearType.BEARER_WIFI) || caps.bearerTypes.includes(connection.NetBearType.BEARER_ETHERNET)) {
          const properties = await connection.getConnectionProperties(net);
          address = properties.linkAddresses.find(item => privateLanAddress(item.address.address))?.address.address || '';
        }
      }
      if (generation !== this.generation || (address === this.address && (!address || this.server))) { return; }
      this.clearInvitation(); await this.stopListening();
      if (generation !== this.generation) { return; }
      this.address = ''; this.local!.address = '';
      if (!address) { return; }
      const server = socket.constructTCPSocketServerInstance(); this.server = server;
      server.on('error', error => { if (this.server === server) { this.disable(); this.fail('listener_failed', error as Error); } });
      server.on('connect', channel => {
        if (!this.enabled || this.server !== server || this.channels.size >= 24) {
          channel.close().catch((error: Error) => this.fail('close_failed', error)); return;
        }
        const link = this.wrap(channel); link.start().catch((error: Error) => link.close(error));
      });
      await server.listen({ address, family: 1, port: COLLABORATION_PORT });
      if (generation !== this.generation) { return; }
      await this.discover(this.context!, generation);
      if (generation !== this.generation) { return; }
      this.address = address; this.local!.address = address;
    } finally { this.refreshing = false; }
  }
  private async stopListening(): Promise<void> {
    const server = this.server; this.server = undefined;
    const discovery = this.discovery; this.discovery = undefined;
    const registered = this.registered; this.registered = undefined; this.found.clear();
    try { discovery?.stopSearchingMDNS(); } catch (error) { this.fail('discovery_stop_failed', error as Error); }
    const close = server?.close().catch((error: Error) => this.fail('listener_close_failed', error));
    if (registered && this.context) {
      await mdns.removeLocalService(this.context, registered).catch((error: Error) => this.fail('unregister_failed', error));
    }
    await close;
  }
  private async discover(context: common.UIAbilityContext, generation: number): Promise<void> {
    const info: mdns.LocalServiceInfo = { serviceType: SERVICE, serviceName: advertisedName(this.local!.key), port: COLLABORATION_PORT };
    const registered = await mdns.addLocalService(context, info);
    if (this.generation !== generation) { await mdns.removeLocalService(context, registered); return; }
    this.registered = registered;
    const discovery = mdns.createDiscoveryService(context, SERVICE); this.discovery = discovery;
    discovery.on('serviceFound', service => {
      mdns.resolveLocalService(context, service).then(resolved => {
        if (this.discovery !== discovery || !resolved.host || !privateLanAddress(resolved.host.address) ||
          resolved.port !== COLLABORATION_PORT) { return; }
        this.found.set(service.serviceName, resolved.host.address); this.connectMembers();
      }).catch((error: Error) => Diagnostics.log('warn', 'collaboration', 'resolve_failed', {}, error));
    });
    discovery.on('serviceLost', service => { if (this.discovery === discovery) { this.found.delete(service.serviceName); } });
    discovery.startSearchingMDNS();
  }
  disable(): void {
    this.generation++; this.enabled = false; this.busy = false; this.joining = undefined; this.clearInvitation();
    clearInterval(this.reconnect); this.reconnect = -1;
    this.stopListening();
    for (const link of Array.from(this.channels)) { link.close(); }
    this.sessions.clear(); this.found.clear(); this.dialing.clear(); this.online = []; this.address = '';
    this.identity?.priKey.clearMem(); this.identity = undefined; this.local = undefined;
  }
  async invite(): Promise<void> {
    const generation = this.generation;
    try {
      if (!this.enabled || !this.address) { throw new Error(t('请连接同一局域网后重试。')); }
      const ticket = await LanCollaborationCrypto.secret();
      if (this.generation !== generation) { return; }
      if (!this.group) { this.remember(util.generateRandomUUID(), []); }
      this.clearInvitation(); this.ticket = ticket; this.expiresAt = Date.now() + 300000;
      const invitation: Invitation = { group: this.group, device: this.local!, ticket };
      this.invitation = PREFIX + JSON.stringify(invitation);
      this.expiry = setTimeout(() => this.clearInvitation(), 300000);
    } catch (error) { this.fail('invitation_failed', error as Error); }
  }
  clearInvitation(): void { clearTimeout(this.expiry); this.ticket = ''; this.expiresAt = 0; this.invitation = ''; }
  join(text: string): void {
    try {
      if (!this.enabled || this.joining || !text.startsWith(PREFIX) || text.length > 1024) { throw new Error(t('无效的设备组二维码。')); }
      const invitation = JSON.parse(text.slice(PREFIX.length)) as Invitation; checkMember(invitation.device);
      if (!/^[0-9a-f-]{36}$/.test(invitation.group) || !/^[a-f0-9]{64}$/.test(invitation.ticket) ||
        !invitation.device.address || invitation.device.key === this.local?.key) { throw new Error(t('无效的设备组二维码。')); }
      if (this.group && invitation.group !== this.group && this.peers.length) { throw new Error(t('请先离开当前设备组。')); }
      if (this.links.has(invitation.device.key)) { this.sessions.select(invitation.device.key); return; }
      if (this.dialing.has(invitation.device.key)) { throw new Error(t('正在连接设备，请稍后重试。')); }
      this.error = ''; this.clearInvitation(); this.joining = invitation; this.dial(invitation.device, invitation);
    } catch (error) { this.fail('join_failed', error as Error); }
  }
  forget(key: string): void {
    try {
      this.remember(this.group, this.peers.filter(item => item.key !== key), this.blocked.concat(key));
      for (const link of Array.from(this.channels)) { if (link.key === key || link.expected === key) { link.close(); } }
      if (this.sessions.selected === key) { this.sessions.select(''); }
    } catch (error) { this.fail('forget_failed', error as Error); }
  }
  leave(): void {
    try { this.remember('', [], []); this.disable(); }
    catch (error) { this.fail('leave_failed', error as Error); }
  }
  endpoint(key: string, value: string): void {
    try {
      value = value.trim();
      if (value && !/^[a-zA-Z0-9.-]{1,253}:[0-9]{1,5}$/.test(value)) { throw new Error(t('请输入主机名和端口。')); }
      const port = Number(value.split(':')[1]); if (value && (port < 1 || port > 65535)) { throw new Error(t('请输入主机名和端口。')); }
      this.remember(this.group, this.peers.map((peer): GroupDevice => peer.key === key ? { key: peer.key, name: peer.name, address: peer.address, endpoint: value } : peer));
      this.connectMembers();
    } catch (error) { this.fail('endpoint_failed', error as Error); }
  }
  private wrap(channel: socket.TCPSocket | socket.TCPSocketConnection, expected: string = '', invitation?: Invitation): CollaborationChannel {
    const link = new CollaborationChannel(channel, this.identity!, this.local!, invitation?.group || this.group,
      this, expected, invitation?.ticket); this.channels.add(link); return link;
  }
  private connectMembers(): void {
    if (!this.enabled) { return; }
    for (const peer of this.peers) {
      if (this.links.has(peer.key) || this.dialing.has(peer.key)) { continue; }
      // A stable initiator avoids duplicate mesh connections. An explicitly configured route can always initiate.
      if (peer.endpoint || (this.address && this.local!.key < peer.key && (this.found.has(advertisedName(peer.key)) || peer.address))) { this.dial(peer); }
    }
  }
  private async dial(peer: GroupDevice, invitation?: Invitation): Promise<void> {
    if (this.dialing.has(peer.key)) { return; }
    this.dialing.add(peer.key);
    const channel = socket.constructTCPSocketInstance();
    const link = this.wrap(channel, peer.key, invitation);
    try {
      let address = this.found.get(advertisedName(peer.key)) || peer.address;
      let port = COLLABORATION_PORT;
      if (!invitation && peer.endpoint && !this.found.has(advertisedName(peer.key))) {
        const parts = peer.endpoint.split(':'); port = Number(parts[1]);
        const addresses = await connection.getAddressesByName(parts[0]);
        address = addresses.find(item => item.family === 1)?.address || '';
      }
      if (!address) { throw new Error(t('执行设备未连接。')); }
      await channel.bind({ address: '0.0.0.0', family: 1, port: 0 });
      if (link.closed) { return; }
      await channel.connect({ address: { address, port, family: 1 }, timeout: 5000 });
      if (!link.closed) { await link.start(); }
    } catch (error) { link.close(error as Error); }
  }
  authorize(link: CollaborationChannel, packet: CollaborationPacket): void {
    if (!this.enabled || !packet.member || !packet.group) { throw new Error('Group disabled'); }
    checkMember(packet.member);
    const joining = link.outgoing && this.joining?.device.key === link.key && this.joining.group === packet.group;
    const invited = !link.outgoing && !!this.ticket && packet.ticket === this.ticket && Date.now() < this.expiresAt;
    if (!joining && (packet.group !== this.group || (!invited && !this.peers.some(peer => peer.key === link.key)))) {
      throw new Error('Device is not a member');
    }
    if (this.blocked.includes(link.key) && !invited && !joining) { throw new Error('Device revoked'); }
    if (!this.peers.some(peer => peer.key === link.key) && this.peers.length >= 64) { throw new Error('Device group is full'); }
    if (invited) { this.clearInvitation(); }
    const before = this.peers.find(peer => peer.key === link.key);
    const member = publicMember(packet.member); member.endpoint = before?.endpoint;
    this.remember(packet.group, this.peers.filter(peer => peer.key !== link.key).concat(member),
      this.blocked.filter(key => key !== link.key));
  }
  opened(link: CollaborationChannel): void {
    const old = this.links.get(link.key);
    if (old) {
      if (old.outgoing === (this.local!.key < link.key)) { link.close(); return; }
      old.close();
    }
    this.links.set(link.key, link); this.online = Array.from(this.links.keys());
    this.sessions.connect(link.key, link);
    if (this.joining?.device.key === link.key) { this.joining = undefined; this.sessions.select(link.key); }
    this.broadcast(); this.connectMembers();
    Diagnostics.log('info', 'collaboration', 'peer_ready', { count: this.online.length });
  }
  private broadcast(): void {
    const packet: CollaborationPacket = { version: 2, kind: 'members', group: this.group, members: this.peers.map(publicMember) };
    for (const link of this.links.values()) { link.send(packet).catch((error: Error) => link.close(error)); }
  }
  received(link: CollaborationChannel, packet: CollaborationPacket): void {
    if (this.links.get(link.key) !== link) { return; }
    if (packet.kind !== 'members') { this.sessions.receive(link.key, packet); return; }
    if (packet.group !== this.group || !Array.isArray(packet.members) || packet.members.length > 64) { throw new Error('Invalid group roster'); }
    const next = this.peers.slice();
    for (const member of packet.members) {
      checkMember(member);
      if (member.key !== this.local!.key && !this.blocked.includes(member.key) && !next.some(peer => peer.key === member.key)) {
        next.push(publicMember(member));
      }
    }
    if (next.length !== this.peers.length) {
      if (next.length > 64) { throw new Error('Device group is full'); }
      this.remember(this.group, next); this.broadcast(); this.connectMembers();
    }
  }
  closed(link: CollaborationChannel, error?: Error): void {
    this.channels.delete(link); if (link.outgoing) { this.dialing.delete(link.expected); }
    if (this.links.get(link.key) === link) {
      this.links.delete(link.key); this.online = Array.from(this.links.keys()); this.sessions.disconnect(link.key);
    }
    if (link.outgoing && this.joining?.device.key === link.expected) {
      this.joining = undefined;
      if (!link.active) { this.fail('pair_failed', error || new Error(t('设备配对失败。'))); return; }
    }
    if (error) { Diagnostics.log('warn', 'collaboration', 'link_failed', {}, error); }
  }
  fail(event: string, error: Error): void {
    this.error = error.message; Diagnostics.log('warn', 'collaboration', event, {}, error);
  }
}
