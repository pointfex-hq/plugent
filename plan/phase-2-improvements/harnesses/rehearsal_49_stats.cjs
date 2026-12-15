// Start before login. SIGINT after the client exits. Explicit container allowlist only.
const {execFileSync} = require('node:child_process');
const names = process.argv.slice(2);
if (!names.length || names.some(n => !/^[a-zA-Z0-9][a-zA-Z0-9_.-]*$/.test(n))) {
  throw Error('Supply rehearsal container names');
}
const docker = (...args) => execFileSync('docker', args, {encoding:'utf8', timeout:30000}).trim();
const inspect = () => docker('inspect','--format','{{.Id}} {{.RestartCount}} {{.State.StartedAt}} {{.State.Running}}',...names);
const initial = inspect();
const peakBytes = {};
function sample() {
  const rows = docker('stats','--no-stream','--format','{{.Name}} {{.MemUsage}}',...names).split('\n');
  if (rows.length !== names.length) throw Error('Incomplete stats');
  for (const row of rows) {
    const match = row.match(/^(\S+) ([\d.]+)(B|KiB|MiB|GiB) /);
    if (!match) throw Error('Unknown stats unit');
    const [, name, size, unit] = match;
    const bytes = Number(size) * 1024 ** ['B','KiB','MiB','GiB'].indexOf(unit);
    peakBytes[name] = Math.max(peakBytes[name] || 0, Math.ceil(bytes));
  }
  console.log(JSON.stringify({at:new Date().toISOString(), peakBytes}));
}
process.once('SIGINT', () => {
  const stable = initial === inspect() && !initial.includes('false');
  console.log(JSON.stringify({stable, peakBytes}));
  process.exit(stable ? 0 : 1);
});
sample();
if (!process.env.PLUGENT_STATS_ONCE) setInterval(sample, 2000);
