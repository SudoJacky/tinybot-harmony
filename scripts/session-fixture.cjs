// Run the real session and view models against the same in-memory services as Hypium.
const { createEtsLoader } = require('./arkts-test.cjs');
const load = createEtsLoader({
  decorators: true,
  kits: { '@ohos/hypium': {} },
  globals: { setTimeout, clearTimeout, console },
  transform: (file, source) => file.endsWith('SessionService.test.ets') ? source + '\nexport { Fixture, seed };' : source
});
const { Fixture, seed } = load('../../test/SessionService.test');

module.exports = { load, Fixture, seed };
