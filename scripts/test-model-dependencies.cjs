// Guard value dependencies after type erasure; interfaces may refer to each other freely.
const fs = require('node:fs'), path = require('node:path');
const { ts, compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets');
const moduleExtensions = ['.ets', '.js'];
function filesIn(directory) {
  return fs.readdirSync(directory, { withFileTypes: true }).flatMap(entry => {
    const file = path.join(directory, entry.name);
    return entry.isDirectory() ? filesIn(file) : moduleExtensions.includes(path.extname(file)) ? [file] : [];
  });
}
const files = filesIn(root), graph = new Map(files.map(file => [file, []]));
for (const file of files) {
  const emitted = compileModule(fs.readFileSync(file, 'utf8'), { decorators: true });
  const tree = ts.createSourceFile(file + '.js', emitted, ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
  function imports(node) {
    if (ts.isCallExpression(node) && ts.isIdentifier(node.expression) && node.expression.text === 'require' &&
      node.arguments.length === 1 && ts.isStringLiteral(node.arguments[0])) {
      const id = node.arguments[0].text;
      if (id.startsWith('.')) {
        const target = path.resolve(path.dirname(file), id);
        const dependency = moduleExtensions.includes(path.extname(target))
          ? (graph.has(target) ? target : undefined)
          : moduleExtensions.map(extension => target + extension).find(candidate => graph.has(candidate));
        if (!dependency) throw Error('Unresolved local dependency: ' + file + ' -> ' + id);
        graph.get(file).push(dependency);
      }
    }
    ts.forEachChild(node, imports);
  }
  imports(tree);
}
const active = new Set(), complete = new Set(), stack = [];
function visit(file) {
  if (active.has(file)) {
    const cycle = stack.slice(stack.indexOf(file)).concat(file).map(item => path.relative(root, item));
    throw Error('Runtime dependency cycle:\n' + cycle.join('\n -> '));
  }
  if (complete.has(file)) return;
  active.add(file); stack.push(file);
  for (const dependency of graph.get(file)) visit(dependency);
  stack.pop(); active.delete(file); complete.add(file);
}
for (const file of files) visit(file);
console.log('PASS ' + files.length + ' ArkTS and JavaScript modules have no runtime dependency cycles; type-only references are excluded');
