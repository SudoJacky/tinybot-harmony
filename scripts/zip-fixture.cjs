const zip = require('node:zlib');

function archive(entries, { descriptor = true } = {}) {
  const flags = descriptor ? 8 : 0;
  const local = [], central = [];
  let offset = 0;
  for (const [name, raw, stored = false] of entries) {
    const nameBytes = Buffer.from(name), plain = Buffer.from(raw);
    const packed = stored ? plain : zip.deflateRawSync(plain);
    const checksum = zip.crc32(plain);
    const header = Buffer.alloc(30);
    header.writeUInt32LE(0x04034b50); header.writeUInt16LE(20, 4); header.writeUInt16LE(flags, 6);
    header.writeUInt16LE(stored ? 0 : 8, 8); header.writeUInt16LE(nameBytes.length, 26);
    const trailer = Buffer.alloc(descriptor ? 16 : 0);
    if (descriptor) trailer.writeUInt32LE(0x08074b50);
    const sizes = descriptor ? trailer.subarray(4) : header.subarray(14);
    sizes.writeUInt32LE(checksum); sizes.writeUInt32LE(packed.length, 4); sizes.writeUInt32LE(plain.length, 8);
    local.push(header, nameBytes, packed, trailer);
    const slot = Buffer.alloc(46);
    slot.writeUInt32LE(0x02014b50); slot.writeUInt16LE(20, 4); slot.writeUInt16LE(20, 6); slot.writeUInt16LE(flags, 8);
    slot.writeUInt16LE(stored ? 0 : 8, 10); slot.writeUInt32LE(checksum, 16); slot.writeUInt32LE(packed.length, 20);
    slot.writeUInt32LE(plain.length, 24); slot.writeUInt16LE(nameBytes.length, 28); slot.writeUInt32LE(offset, 42);
    central.push(slot, nameBytes);
    offset += header.length + nameBytes.length + packed.length + trailer.length;
  }
  const directory = Buffer.concat(central), footer = Buffer.alloc(22);
  footer.writeUInt32LE(0x06054b50); footer.writeUInt16LE(entries.length, 8); footer.writeUInt16LE(entries.length, 10);
  footer.writeUInt32LE(directory.length, 12); footer.writeUInt32LE(offset, 16);
  return Buffer.concat([...local, directory, footer]);
}

const zlib = {
  ReturnStatus: { STREAM_END: 1 },
  CompressFlushMode: { FINISH: 4 },
  createChecksumSync: () => ({ crc32: (crc, data) => zip.crc32(Buffer.from(data), crc) }),
  createZipSync() {
    let result, inflate;
    return {
      inflateInit2(stream, bits) {
        if (bits !== 31 && bits !== -15) throw Error('Unexpected inflate mode: ' + bits);
        inflate = bits === 31 ? zip.gunzipSync : zip.inflateRawSync;
      },
      inflateEnd() {},
      async inflate(stream) {
        const output = inflate(Buffer.from(stream.nextIn), { maxOutputLength: stream.availableOut, info: true });
        new Uint8Array(stream.nextOut).set(output.buffer);
        result = { totalIn: output.engine.bytesWritten, totalOut: output.buffer.length };
        return 1;
      },
      getZStream() { return result; }
    };
  }
};

module.exports = { archive, zlib };
