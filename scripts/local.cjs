'use strict';

async function local() {
  const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),crypto=require('node:crypto');
  const {execFileSync}=require('node:child_process');
  const root=fs.realpathSync.native(path.resolve(__dirname,'..'));
  const mode=process.argv[2];
  if(!['live','offline','live-init','start','resume','stop','check','test','status'].includes(mode))throw Error('Use start, resume, check, status, stop, test, live-init, live or offline');
  const id=crypto.createHash('sha256').update(root).digest('hex').slice(0,12);
  const testing=mode==='test';
  const project=testing?'plugent_test_'+crypto.randomBytes(6).toString('hex'):'plugent_local_'+id;
  const env={...process.env};
  for(const key of Object.keys(env))if(/^(GATE1_|COMPOSE_|PLUGENT_)/i.test(key))delete env[key];
const frontendUrl = process.env.PLUGENT_FRONTEND_URL?.trim().replace(/\/+$/, '');
if (frontendUrl && /^https?:\/\/[^\s/]+$/i.test(frontendUrl)) env.PLUGENT_FRONTEND_URL = frontendUrl;
  const run=(file,args,quiet=false)=>execFileSync(file,args,{cwd:root,env,encoding:'utf8',stdio:quiet?['ignore','pipe','inherit']:'inherit'});
  // Separate checkouts and test runs also need networks on hosts with exhausted default pools.
  const subnet=crypto.createHash('sha256').update(project).digest();
  const prefix='10.'+(128+subnet[0]%100)+'.';
  env.GATE1_INTERNAL_SUBNET=prefix+(subnet[1]&254)+'.0/24';
  env.GATE1_ACCESS_SUBNET=prefix+(subnet[1]|1)+'.0/24';
  if(run('docker',['info','--format','{{.OSType}}'],true).trim()!=='linux')throw Error('Use Docker in Linux containers mode');
  const secrets=()=>Object.fromEntries(['SECRET_KEY_BASE','RUNTIME_PASSWORD','MIGRATOR_PASSWORD','REDIS_PASSWORD'].map(k=>['GATE1_'+k,crypto.randomBytes(48).toString('hex')]));
  const state=path.join(os.homedir(),'.plugent',id);
  let settings;
  if(testing) settings=secrets();
  else {
    const file=path.join(state,'local.json');
    if(!fs.existsSync(file)){
      if(mode!=='start')throw Error('No local stack for this checkout');
      if(run('docker',['volume','ls','--filter','label=com.docker.compose.project='+project,'-q'],true).trim())throw Error('Existing volumes found. Recover the matching local settings before proceeding.');
      fs.mkdirSync(state,{recursive:true,mode:0o700});
      fs.writeFileSync(file,JSON.stringify({...secrets(),GATE1_WEB_PORT:3310,GATE1_MAIL_PORT:3812},null,2),{flag:'wx',mode:0o600});
    }
    settings=JSON.parse(fs.readFileSync(file,'utf8'));
    for(const port of [settings.GATE1_WEB_PORT,settings.GATE1_MAIL_PORT])if(!Number.isInteger(port)||port<1024||port>65535)throw Error('Invalid local port');
    console.log('Private settings directory',state);
  }
  for(const key of Object.keys(settings))if(/^GATE1_(WEB_PORT|MAIL_PORT|SECRET_KEY_BASE|RUNTIME_PASSWORD|MIGRATOR_PASSWORD|REDIS_PASSWORD)$/.test(key))env[key]=String(settings[key]);
  // Domain-separated per installation. Only postgres and the dedicated client receive this login.
  env.GATE1_PUBLISHER_PASSWORD=crypto.createHmac('sha256',env.GATE1_MIGRATOR_PASSWORD).update('publisher/v1').digest('hex');
  env.PLUGENT_IMAGE=testing?'plugent-test:'+id:'plugent-local:'+id;
  const flags=['compose','-p',project,'-f','ops/local/compose.yaml'];
  // Optional meaning search: local.json can name a private Docker volume holding the pinned text model.
  // Tests always run without it, so they cover keyword and spelling search.
  const textModel = testing ? undefined : settings.textModelVolume;
  const textEncoder = textModel !== undefined && textModel !== null && textModel !== '';
  if (textEncoder) {
    if (typeof textModel !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$/.test(textModel)) throw Error('Invalid textModelVolume in local.json');
    if (!['stop', 'status'].includes(mode)) {
      try { run('docker', ['volume', 'inspect', '--format', '{{.Name}}', textModel], true); }
      catch { throw Error('Create and fill the Docker volume named by textModelVolume first (see README).'); }
    }
    env.PLUGENT_TEXT_MODEL_VOLUME = textModel;
    flags.push('-f', 'PlugentBrain/docker/plugent-text/compose.local.yaml');
  }
  const extraServices = textEncoder ? ['text-encoder'] : [];
  const compose=(...args)=>run('docker',[...flags,...args]);
  if(mode==='stop')return compose('stop');
  if(mode==='status')return compose('ps');
  const url='http://127.0.0.1:'+settings.GATE1_WEB_PORT;
  const health=async()=>{
    compose('ps');
    for(let i=0;i<60;i++){
      const ids=run('docker',[...flags,'ps','--status','running','--services'],true).trim().split(/\s+/);
      const missing=['rails','sidekiq','publisher','redis','postgres','mailpit','loopback',...extraServices].filter(name=>!ids.includes(name));
      if(missing.length){
        if(i>=10)throw Error('Not running: '+missing.join(', '));
        await new Promise(resolve=>setTimeout(resolve,1000));
        continue;
      }
      try{
        const result=await fetch(url+'/health',{redirect:'manual',signal:AbortSignal.timeout(2500)});
        const publisher = run('docker',[...flags,'ps','-q','publisher'],true).trim();
        if(result.status===200 && publisher && run('docker',['inspect','--format','{{if .State.Health}}{{.State.Health.Status}}{{end}}',publisher],true).trim()==='healthy'){
          console.log('Health check passed. Open http://localhost:'+settings.GATE1_WEB_PORT+' and Mailpit at http://localhost:'+settings.GATE1_MAIL_PORT);
          return;
        }
      }catch{}
      await new Promise(resolve=>setTimeout(resolve,2000));
    }
    throw Error('Health check failed. Check Rails, worker and publisher health.');
  };
  if (['live-init', 'live', 'offline'].includes(mode)) {
    const privateFile = require('./provider-slot.cjs').resolveSlot(state, mode === 'live' ? process.argv[3] : undefined);
    if (mode === 'live-init') {
      if (!fs.existsSync(privateFile)) {
        const config = {
          baseUrl: '', model: 'laguna-xs-2-1', apiKey: '',
          inputUsdPerMillion: null, outputUsdPerMillion: null, cachedInputUsdPerMillion: null, dailyBdt: null
        };
        fs.writeFileSync(privateFile, JSON.stringify(config, null, 2), {flag: 'wx', mode: 0o600});
      }
      console.log('Private OpenAI-compatible profile', privateFile);
      return;
    }
    flags.push('-f', 'ops/local/development.yaml');
    if (mode === 'live') {
      let profile;
      try {
        profile = JSON.parse(fs.readFileSync(privateFile, 'utf8').replace(/^\uFEFF/, ''));
        require('./provider-slot.cjs').checkSlot(process.argv[3], profile);
        const endpoint = new URL(profile.baseUrl);
        const freeLaguna = profile.baseUrl === 'https://api.torveai.com/v1' &&
          profile.model === 'laguna-xs-2-1' && profile.inputUsdPerMillion === 0 && profile.outputUsdPerMillion === 0;
        const freeTokenHarbor = profile.baseUrl === 'https://tokenharbor.ai/v1' &&
          typeof profile.model === 'string' && profile.model.endsWith(':free') &&
          profile.inputUsdPerMillion === 0 && profile.outputUsdPerMillion === 0;
        const validRates = freeLaguna || freeTokenHarbor || [profile.inputUsdPerMillion, profile.outputUsdPerMillion]
          .every(value => Number.isFinite(value) && value > 0 && value <= 100000);
        // Optional discounted rate for prompt tokens the provider reports as cached. Absent means full price.
        const cachedRate = profile.cachedInputUsdPerMillion;
        const validCachedRate = cachedRate === undefined || cachedRate === null ||
          (Number.isFinite(cachedRate) && cachedRate >= 0 && cachedRate <= profile.inputUsdPerMillion);
        if (endpoint.protocol !== 'https:' || endpoint.username || endpoint.password || endpoint.search || endpoint.hash ||
            !/^[\w./:-]{1,100}$/.test(profile.model) || typeof profile.apiKey !== 'string' ||
            !/^\S+$/.test(profile.apiKey) || !validRates || !validCachedRate ||
            !Number.isFinite(profile.dailyBdt) || profile.dailyBdt > 100000 ||
            !Number.isSafeInteger(profile.dailyBdt * 1e6) || profile.dailyBdt * 1e6 < 1) throw Error();
      } catch {
        throw Error('Remove any retired reply settings. Complete the selected private profile with an HTTPS API root, model, key, valid USD rates ' +
          '(cachedInputUsdPerMillion optional, at most the input rate) and daily BDT cap.');
      }
      env.PLUGENT_PROFILE_FILE = privateFile;
      env.PLUGENT_PROFILE_MODEL = profile.model;
      env.PLUGENT_PROFILE_URL = profile.baseUrl.replace(/\/+$/, '');
      env.PLUGENT_INPUT_RATE = String(profile.inputUsdPerMillion);
      env.PLUGENT_OUTPUT_RATE = String(profile.outputUsdPerMillion);
      env.PLUGENT_CACHED_INPUT_RATE = Number.isFinite(profile.cachedInputUsdPerMillion)
        ? String(profile.cachedInputUsdPerMillion) : '';
      env.PLUGENT_DAILY_CAP = String(profile.dailyBdt * 1e6);
      flags.push('-f', 'ops/local/live.yaml');
    }
    const assets = [path.join(root, 'PlugentBrain', 'public', 'vite'), path.join(state, 'showcase-vite')]
      .find(dir => fs.existsSync(path.join(dir, '.vite', 'manifest.json')));
    if (assets) {
      env.PLUGENT_SHOWCASE_ASSETS = assets;
      flags.push('-f', 'ops/local/showcase-assets.yaml');
    }
    compose('config', '--quiet');
    compose('up', '-d', '--no-deps', '--force-recreate', '--pull', 'never', 'rails', 'sidekiq');
    return health();
  }
  if(mode==='check')return health();
  if (mode === 'resume') {
    // Never restart an old worker with provider access or a legacy publisher.
    const containers = run('docker', [...flags, 'ps', '-aq', 'sidekiq', 'publisher'], true).trim().split(/\s+/);
    if (containers.length !== 2) throw Error('Missing containers. Run start first.');
    const services = JSON.parse(run('docker', ['inspect', ...containers], true));
    if (services.some(({Config}) => Config.Env.some(key => key.startsWith('PLUGENT_LIVE_PROFILE=')) ||
        (Config.Labels['com.docker.compose.service'] === 'publisher' && !Config.Healthcheck))) {
      throw Error('Run start to recreate the offline stack before resuming.');
    }
    compose('start', 'postgres', 'redis', 'mailpit', 'rails', 'sidekiq', 'publisher', 'loopback', ...extraServices);
    return health();
  }
  // Read this checkout explicitly, even if it was moved from a nested directory.
  const git = (...args) => run('git', ['--git-dir=.git', '--work-tree=.', ...args], true).trim();
  // GitHub ZIP downloads have no Git metadata. Never use a parent repository.
  const checkout = fs.existsSync(path.join(root, '.git'));
  const sha = checkout ? git('rev-parse', 'HEAD') : 'source-archive';
  const dirty = checkout && git('status', '--porcelain', '--', 'PlugentBrain');
  const build=['build','-f','PlugentBrain/docker/Dockerfile','-t',env.PLUGENT_IMAGE,'--build-arg','PLUGENT_REVISION='+sha+(dirty?'-modified':'')];
  if(testing)for(const arg of ['RAILS_ENV=test','BUNDLE_WITHOUT=','EXECJS_RUNTIME=Node'])build.push('--build-arg',arg);
  compose('config','--quiet');
  const reuseTestImage=testing && process.argv[3]==='--reuse-test-image';
  if(reuseTestImage){
    // Reuse only dependencies from an explicitly selected local development image.
    const base=process.argv[4];
    if(!base)throw Error('Supply a local development image after --reuse-test-image');
    run('docker',['image','inspect','--format','{{.Id}}',base],true);
    const assets='plugent-local:'+id;
    run('docker',['image','inspect','--format','{{.Id}}',assets],true);
    run('docker',['build','-f','ops/local/Dockerfile.test-local',
      '--build-arg','BASE='+base,'--build-arg','ASSETS='+assets,'-t',env.PLUGENT_IMAGE,'PlugentBrain']);
  }else{
    run('docker',[...build,'PlugentBrain']);
  }
  if (textEncoder) run('docker', ['build', '-t', 'plugent-text-encoder:local', 'PlugentBrain/docker/plugent-text']);
  if(testing){
    // Every test gets its own random Compose project, database, Redis and storage.
    try{
      compose('up','-d','--wait','postgres','redis','mailpit');
      compose('run','--no-deps','--rm','--entrypoint','sh',
        '-e','RAILS_ENV=test','-e','NODE_ENV=test','-e','POSTGRES_DATABASE=plugent_test',
        '-e','PLUGENT_DISPOSABLE_STACK=1','-e','BUNDLE_WITHOUT=','-e','EXECJS_RUNTIME=Node',
        '-v',path.join(root,'ops')+':/ops:ro','-v',path.join(root,'tools')+':/tools:ro',
        'migrate','-ec',[
          'bundle exec rails db:create db:schema:load',
          // Build once before Rails starts so the first view spec doesn't compile assets under load.
          ...(reuseTestImage ? [] : ['GOMAXPROCS=2 PLUGENT_ASSET_SOURCE_MAPS=false pnpm exec vite build --mode test']),
          'export VITE_RUBY_AUTO_BUILD=false',
          [
            'bundle exec rspec --options /dev/null',
            'spec/controllers/api/v1/accounts_controller_spec.rb',
            'spec/controllers/api/v1/accounts/agents_controller_spec.rb',
            'spec/controllers/api/v1/accounts/inbox_members_controller_spec.rb',
            'spec/controllers/api/v1/accounts/team_members_controller_spec.rb',
            'spec/controllers/api/v1/accounts/teams_controller_spec.rb',
            'spec/controllers/platform/api/v1/account_users_controller_spec.rb',
            'spec/controllers/super_admin/account_users_controller_spec.rb',
            'spec/jobs/webhooks/facebook_events_job_spec.rb',
            'spec/lib/integrations/facebook/message_parser_spec.rb',
            'spec/builders/messages/facebook/message_builder_spec.rb',
            "$(find spec -type f -name '*_spec.rb' -path '*plugent*')"
          ].join(' '),
          [
            'pnpm exec vitest run --minWorkers=1 --maxWorkers=2',
            'app/javascript/dashboard/routes/dashboard/plugent',
            'app/javascript/dashboard/modules/command-bar/composables/specs/useGoToCommands.spec.js',
            'app/javascript/dashboard/composables/commands/spec/useGoToCommandHotKeys.spec.js'
          ].join(' '),
          'bundle exec ruby /tools/agent/option_b_scorecard_test.rb'
        ].join('\n'));
    }finally{
      compose('down','--volumes');
    }
    return;
  }
  compose('up','-d','--wait','postgres','redis','mailpit');
  compose('stop','rails','sidekiq','publisher','loopback');
  compose('run','--no-deps','--rm','migrate');
  for(const sql of ['restricted-runtime','phase1-runtime','publisher'])compose('exec','-T','postgres','psql','-X','-v','ON_ERROR_STOP=1','-U','gate1_migrator','-d','plugent_gate1','-f','/gate1/'+sql+'.sql');
  compose('up','-d','--pull','never','rails','sidekiq','publisher','loopback',...extraServices);
  await health();
}

local().catch(e => { console.error(e.message); process.exitCode = 1; });
