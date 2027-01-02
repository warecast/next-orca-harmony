import { execFileSync } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { arch, cpus, homedir, platform } from 'node:os'
import { dirname, join, relative, resolve } from 'node:path'
import { performance } from 'node:perf_hooks'
import { pathToFileURL } from 'node:url'
import {
  GHOSTTY_OPTIMIZE_MODE,
  GHOSTTY_UPSTREAM_COMMIT,
  GHOSTTY_UPSTREAM_TAG,
  GHOSTTY_ZIG_VERSION
} from './build-libghostty-vt.mjs'
import { ROOT_DIR, parseCliArgs } from './deveco-toolchain.mjs'

const [CACHE_DIR, GHOSTTY_DIR, BENCH_DIR, DATASETS_DIR] = [
  '.cache/ghostty-vt',
  '.cache/ghostty-vt/ghostty',
  '.cache/ghostty-vt/bench',
  '.cache/ghostty-vt/bench/datasets'
].map((p) => resolve(ROOT_DIR, p))
const [HOST_OUT_DIR, HOST_LIB, HOST_INCLUDE] = ['', '/lib/libghostty-vt.a', '/include'].map((s) =>
  resolve(BENCH_DIR, `host-out${s}`)
)
const [BENCH_C, BENCH_BIN] = ['bench_ghostty.c', 'bench_ghostty'].map((f) => resolve(BENCH_DIR, f))
const VIEWPORTS = '44x36,62x28,120x38,160x48,52x20'.split(',').map((s) => s.split('x').map(Number))
const DATASET_NAMES = 'ascii_1m,ascii_5m,agent_tui_2m,agent_tui_frames,scrollback_10k'.split(',')
const WORKLOADS =
  'ascii_1m_64k|1 MiB ASCII, 64 KiB chunks, 10k scrollback;ascii_5m_64k|5 MiB ASCII, 64 KiB chunks, 10k scrollback;agent_tui_2m_64k|2 MiB Agent TUI burst (RGB SGR, CUP, sync2026, CJK);agent_tui_frame|200 Agent TUI frames x 5 rounds per-frame latency;scrollback_5k_resize_50|5k scrollback feed + 50x resize;scrollback_10k_resize_50|10k scrollback feed + 50x resize;key_encoding_100k|100k key events (Kitty >3u vs JS mirror);memory_5x_10k_5m|5 retained terminals (10k scrollback + 5 MiB ASCII)'
    .split(';')
    .map((s) => ({ id: s.split('|')[0], description: s.split('|')[1] }))
const BENCH_GHOSTTY_C = `#include <stdbool.h>\n#include <stdint.h>\n#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <sys/resource.h>\n#include <time.h>\n#include <ghostty/vt.h>\nstatic uint64_t now_ns(void){struct timespec ts;clock_gettime(CLOCK_MONOTONIC,&ts);return (uint64_t)ts.tv_sec*1000000000ULL+(uint64_t)ts.tv_nsec;}\nstatic uint8_t* read_all(const char* d,const char* f,size_t* len){char p[1024];snprintf(p,sizeof(p),"%s/%s",d,f);FILE* fp=fopen(p,"rb");if(!fp){fprintf(stderr,"open failed: %s\\n",p);exit(1);}fseek(fp,0,SEEK_END);long sz=ftell(fp);fseek(fp,0,SEEK_SET);if(sz<0){fclose(fp);exit(1);}uint8_t* b=(uint8_t*)malloc((size_t)sz);if(!b){fclose(fp);exit(1);}size_t n=fread(b,1,(size_t)sz,fp);fclose(fp);if(n!=(size_t)sz){free(b);exit(1);}*len=n;return b;}\nstatic int cmp_d(const void* a,const void* b){double da=*(const double*)a,db=*(const double*)b;return (da>db)-(da<db);}\nstatic void stats_ms(double* a,size_t n,double* avg,double* p50,double* p95,double* mx){double s=0;for(size_t i=0;i<n;i++)s+=a[i];*avg=s/(double)n;qsort(a,n,sizeof(double),cmp_d);*p50=a[n/2];size_t k=(size_t)((double)n*0.95);*p95=a[k>=n?n-1:k];*mx=a[n-1];}\nstatic long max_rss_kb(void){struct rusage ru;getrusage(RUSAGE_SELF,&ru);\n#ifdef __APPLE__\nreturn ru.ru_maxrss/1024L;\n#else\nreturn ru.ru_maxrss;\n#endif\n}\nstatic GhosttyTerminal new_term(uint16_t c,uint16_t r,size_t sb){GhosttyTerminal t=NULL;size_t mb=16u*1024u*1024u;if(ghostty_terminal_new(NULL,&t,c,r)!=GHOSTTY_SUCCESS||!t)exit(1);ghostty_terminal_set(t,GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES,&mb);ghostty_terminal_set(t,GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES,&sb);return t;}\nstatic void feed_64k(GhosttyTerminal t,const uint8_t* d,size_t len){for(size_t o=0;o<len;o+=65536)ghostty_terminal_vt_write(t,d+o,o+65536>len?len-o:65536);}\nstatic void b_tput(const char* name,const uint8_t* d,size_t len,int it,int rs){double* ms=(double*)malloc(sizeof(double)*(size_t)it);if(!ms)exit(1);for(int i=-1;i<it;i++){GhosttyTerminal t=new_term(80,24,10000);GhosttyRenderState r=NULL;if(rs)ghostty_render_state_new(NULL,&r);uint64_t t0=now_ns();feed_64k(t,d,len);if(rs)ghostty_render_state_update(r,t);uint64_t t1=now_ns();if(i>=0)ms[i]=(double)(t1-t0)/1e6;if(rs)ghostty_render_state_free(r);ghostty_terminal_free(t);}double avg,p50,p95,mx,mb=(double)len/1048576.0;stats_ms(ms,(size_t)it,&avg,&p50,&p95,&mx);free(ms);printf("    \\"%s\\":{\\"bytes\\":%zu,\\"iterations\\":%d,\\"avg_ms\\":%.3f,\\"p50_ms\\":%.3f,\\"p95_ms\\":%.3f,\\"max_ms\\":%.3f,\\"mb_per_s_avg\\":%.2f,\\"mb_per_s_p50\\":%.2f},\\n",name,len,it,avg,p50,p95,mx,mb/(avg/1000.0),mb/(p50/1000.0));}\nstatic void b_frames(const uint8_t* buf,size_t len,int rs){if(len<4)exit(1);uint32_t cnt=0;memcpy(&cnt,buf,4);const uint8_t** p=(const uint8_t**)malloc(sizeof(uint8_t*)*cnt);uint32_t* l=(uint32_t*)malloc(sizeof(uint32_t)*cnt);if(!p||!l)exit(1);for(uint32_t i=0,o=4;i<cnt;i++){memcpy(&l[i],buf+o,4);p[i]=buf+o+4;o+=4+l[i];}size_t tot=(size_t)cnt*5,k=0;double* ms=(double*)malloc(sizeof(double)*tot);if(!ms)exit(1);for(int r=-1;r<5;r++){GhosttyTerminal t=new_term(80,30,10000);GhosttyRenderState s=NULL;if(rs)ghostty_render_state_new(NULL,&s);for(uint32_t i=0;i<cnt;i++){uint64_t t0=now_ns();ghostty_terminal_vt_write(t,p[i],l[i]);if(rs)ghostty_render_state_update(s,t);uint64_t t1=now_ns();if(r>=0)ms[k++]=(double)(t1-t0)/1e6;}if(rs)ghostty_render_state_free(s);ghostty_terminal_free(t);}double avg,p50,p95,mx;stats_ms(ms,tot,&avg,&p50,&p95,&mx);free(ms);free(p);free(l);printf("    \\"%s\\":{\\"frames\\":%u,\\"samples\\":%zu,\\"avg_ms\\":%.5f,\\"p50_ms\\":%.5f,\\"p95_ms\\":%.5f,\\"max_ms\\":%.5f},\\n",rs?"agent_tui_frame_vt_plus_render_state":"agent_tui_frame_vt_only",cnt,tot,avg,p50,p95,mx);}\nstatic void b_sb_resize(const uint8_t* d,size_t len,size_t sb,const char* label){static const uint16_t sz[5][2]={{44,36},{62,28},{120,38},{160,48},{52,20}};double fm[5],rm[5],pm[250];size_t pi=0;for(int it=-1;it<5;it++){GhosttyTerminal t=new_term(80,24,sb);uint64_t f0=now_ns();feed_64k(t,d,len);uint64_t f1=now_ns();uint64_t r0=now_ns();for(int c=0;c<50;c++){uint64_t s0=now_ns();ghostty_terminal_resize(t,sz[c%5][0],sz[c%5][1],9,18);uint64_t s1=now_ns();if(it>=0)pm[pi++]=(double)(s1-s0)/1e6;}uint64_t r1=now_ns();if(it>=0){fm[it]=(double)(f1-f0)/1e6;rm[it]=(double)(r1-r0)/1e6;}ghostty_terminal_free(t);}double fa,fp50,fp95,fx,ra,rp50,rp95,rx,pa,pp50,pp95,px;stats_ms(fm,5,&fa,&fp50,&fp95,&fx);stats_ms(rm,5,&ra,&rp50,&rp95,&rx);stats_ms(pm,250,&pa,&pp50,&pp95,&px);printf("    \\"%s\\":{\\"scrollback\\":%zu,\\"feed_avg_ms\\":%.3f,\\"resize_50_avg_ms\\":%.3f,\\"resize_50_p50_ms\\":%.3f,\\"resize_50_p95_ms\\":%.3f,\\"single_resize_avg_ms\\":%.4f,\\"single_resize_p50_ms\\":%.4f,\\"single_resize_p95_ms\\":%.4f},\\n",label,sb,fa,ra,rp50,rp95,pa,pp50,pp95);}\nstatic void b_keys(void){GhosttyTerminal t=new_term(80,24,10000);const char* s0="\\x1b[?1h\\x1b[>3u";ghostty_terminal_vt_write(t,(const uint8_t*)s0,strlen(s0));GhosttyKeyEncoder enc=NULL;GhosttyKeyEvent ev=NULL;if(ghostty_key_encoder_new(NULL,&enc)!=GHOSTTY_SUCCESS||!enc)exit(1);ghostty_key_event_new(NULL,&ev);static const struct{GhosttyKey k;GhosttyMods m;const char* u;}K[8]={{GHOSTTY_KEY_ARROW_UP,0,""},{GHOSTTY_KEY_ARROW_DOWN,0,""},{GHOSTTY_KEY_C,GHOSTTY_MODS_CTRL,""},{GHOSTTY_KEY_F,GHOSTTY_MODS_ALT,"f"},{GHOSTTY_KEY_ENTER,0,"\\r"},{GHOSTTY_KEY_A,0,"a"},{GHOSTTY_KEY_TAB,GHOSTTY_MODS_SHIFT,""},{GHOSTTY_KEY_F5,0,""}};uint8_t out[128];size_t wr=0,tot=0;uint64_t t0=now_ns();for(int i=0;i<100000;i++){ghostty_key_encoder_set_from_terminal(enc,t);ghostty_key_event_set_action(ev,GHOSTTY_KEY_ACTION_PRESS);ghostty_key_event_set_key(ev,K[i&7].k);ghostty_key_event_set_mods(ev,K[i&7].m);ghostty_key_event_set_composing(ev,false);GhosttyString gs={(const uint8_t*)K[i&7].u,strlen(K[i&7].u)};ghostty_key_event_set_utf8(ev,gs);ghostty_key_encoder_encode(enc,ev,out,sizeof(out),&wr);tot+=wr;}uint64_t t1=now_ns();printf("    \\"key_encoding_100k\\":{\\"count\\":100000,\\"total_ms\\":%.3f,\\"ns_per_key\\":%.1f,\\"encoded_bytes\\":%zu},\\n",(double)(t1-t0)/1e6,(double)(t1-t0)/100000.0,tot);ghostty_key_event_free(ev);ghostty_key_encoder_free(enc);ghostty_terminal_free(t);}\nstatic int run_mem5x(const char* d){size_t sl=0,al=0;uint8_t* sb=read_all(d,"scrollback_10k.bin",&sl);uint8_t* a5=read_all(d,"ascii_5m.bin",&al);GhosttyTerminal w=new_term(80,24,10000);feed_64k(w,sb,sl);feed_64k(w,a5,al);ghostty_terminal_free(w);long before=max_rss_kb();GhosttyTerminal ts[5];for(int i=0;i<5;i++){ts[i]=new_term(80,24,10000);feed_64k(ts[i],sb,sl);feed_64k(ts[i],a5,al);}long after=max_rss_kb();printf("{\\"engine\\":\\"libghostty-vt\\",\\"retained_terminals\\":5,\\"scrollback\\":10000,\\"rss_before_kb\\":%ld,\\"rss_after_kb\\":%ld,\\"rss_per_term_kb\\":%ld}\\n",before,after,(after-before)/5L);for(int i=0;i<5;i++)ghostty_terminal_free(ts[i]);free(sb);free(a5);return 0;}\nint main(int argc,char** argv){if(argc<2)return 1;const char* d=argv[1];const char* v="unknown";for(int i=2;i<argc;i++){if(!strcmp(argv[i],"--mem5x"))return run_mem5x(d);if(!strcmp(argv[i],"--version")&&i+1<argc)v=argv[++i];}size_t a1l,a5l,tl,fl,sl;uint8_t* a1=read_all(d,"ascii_1m.bin",&a1l);uint8_t* a5=read_all(d,"ascii_5m.bin",&a5l);uint8_t* tu=read_all(d,"agent_tui_2m.bin",&tl);uint8_t* fr=read_all(d,"agent_tui_frames.bin",&fl);uint8_t* sb=read_all(d,"scrollback_10k.bin",&sl);printf("{\\n  \\"engine\\":\\"libghostty-vt\\",\\n  \\"version\\":\\"%s\\",\\n  \\"results\\":{\\n",v);b_tput("ascii_1m_64k_vt_only",a1,a1l,20,0);b_tput("ascii_1m_64k_vt_plus_render_state",a1,a1l,20,1);b_tput("ascii_5m_64k_vt_only",a5,a5l,10,0);b_tput("ascii_5m_64k_vt_plus_render_state",a5,a5l,10,1);b_tput("agent_tui_2m_64k_vt_only",tu,tl,15,0);b_tput("agent_tui_2m_64k_vt_plus_render_state",tu,tl,15,1);b_frames(fr,fl,0);b_frames(fr,fl,1);b_sb_resize(sb,sl,5000,"scrollback_5k_resize_50");b_sb_resize(sb,sl,10000,"scrollback_10k_resize_50");b_keys();printf("    \\"rss_max_kb\\":%ld\\n  }\\n}\\n",max_rss_kb());free(a1);free(a5);free(tu);free(fr);free(sb);return 0;}`

const toRel = (p) => relative(ROOT_DIR, p).replaceAll('\\', '/')
const round = (v, d = 5) => Number(v.toFixed(d))
const runQuiet = (c, a) => {
  try {
    return execFileSync(c, a, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim()
  } catch {
    return ''
  }
}
const whichBin = (name) => runQuiet('which', [name]).split(/\r?\n/)[0] ?? ''
const semverGte = (a, b) => {
  const [pa, pb] = [a, b].map((v) => /(\d+)\.(\d+)\.(\d+)/.exec(String(v))?.slice(1).map(Number))
  const d = pa && pb ? pa.findIndex((n, i) => n !== pb[i]) : -2
  return d === -1 || (d >= 0 && pa[d] > pb[d])
}
const readMinZig = () => {
  const z = resolve(GHOSTTY_DIR, 'build.zig.zon')
  return (
    (existsSync(z) && /\.minimum_zig_version\s*=\s*"([^"]+)"/.exec(readFileSync(z, 'utf8'))?.[1]) ||
    GHOSTTY_ZIG_VERSION
  )
}
const resolveZig = (req) => {
  const pz = whichBin('zig')
  const pv = pz ? runQuiet(pz, ['version']) : ''
  if (pz && semverGte(pv, req)) {
    return { cmd: pz, prefixArgs: [], version: pv, source: 'path' }
  }
  const mise =
    whichBin('mise') ||
    (existsSync(join(homedir(), '.local/bin/mise')) ? join(homedir(), '.local/bin/mise') : '')
  const prefixArgs = ['exec', `zig@${req}`, '--', 'zig']
  const mv = mise ? runQuiet(mise, [...prefixArgs, 'version']) : ''
  return semverGte(mv, req)
    ? { cmd: mise, prefixArgs, version: mv, source: `mise:zig@${req}` }
    : null
}
const resolveXterm = () => {
  const req = createRequire(join(ROOT_DIR, 'package.json'))
  try {
    const pkg = JSON.parse(readFileSync(req.resolve('@xterm/headless/package.json'), 'utf8'))
    return { Terminal: req('@xterm/headless').Terminal, version: String(pkg.version ?? 'unknown') }
  } catch {
    return null
  }
}
const repeatToBytes = (bufs, target) => {
  const out = []
  let tot = 0
  for (let i = 0; tot < target; i++) {
    const b = bufs[i % bufs.length]
    const s = tot + b.length > target ? b.subarray(0, target - tot) : b
    out.push(s)
    tot += s.length
  }
  return Buffer.concat(out, target)
}
function ensureDatasets() {
  mkdirSync(DATASETS_DIR, { recursive: true })
  const files = DATASET_NAMES.map((n) => `${n}.bin`)
  if (files.every((n) => existsSync(join(DATASETS_DIR, n)))) {
    return
  }
  const ascii =
    '[12:04:11.203] INFO  worker-3  compiling module harmony/entry/src/main/ets/app.ts\n[12:04:11.204] DEBUG transport ssh frame=10482 bytes=4096 rtt_ms=14.2 queued=0\n[12:04:11.205] INFO  linker    resolved 248 symbols across 12 translation units\n[12:04:11.206] WARN  cache     evicted 16 stale entries (budget 64 MiB -> 48 MiB)\nsrc/terminal/parser.zig:412:19: note: fast SIMD scan path selected for ASCII\nPASS  harmony/scripts/ghostty-vt-native-regressions.mjs (18 tests in 342ms)\n0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-./:=+()[]{}<>\ngit status --short && pnpm check:changed && pnpm harmony:check-boundary       '
      .split('\n')
      .map((s) => Buffer.from(`${s}\r\n`, 'utf8'))
  const toks =
    'Analyzing architecture diff across modules terminal renderer buffer scrollback dirty-row pipeline verification complete 重构完成 正在检查 渲染管线 性能基准 测试通过'.split(
      ' '
    )
  let seed = 0x51a7c3d1
  const rand = () => ((seed ^= seed << 13), (seed ^= seed >>> 17), (seed ^= seed << 5), seed >>> 0)
  const frames = Array.from({ length: 200 }, (_, f) => {
    const rgb = `${60 + ((f * 7) % 180)};${110 + ((f * 13) % 130)};${140 + ((f * 17) % 110)}`
    const p = [
      `\x1b[?2026h\x1b[?25l\x1b[1;1H\x1b[2K\x1b[38;2;${rgb}m╭${'─'.repeat(78)}╮\x1b[0m\x1b[2;1H\x1b[2K\x1b[38;2;${rgb}m│\x1b[0m \x1b[1;38;2;255;215;120m${'⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'[f % 10]} Agent Turn #${String(f + 1).padStart(4, '0')}\x1b[0m \x1b[38;2;140;155;180mmodel=gemini-pro tokens=${1200 + f * 19} tps=${68 + (f % 25)}\x1b[0m \x1b[38;2;${rgb}m\x1b[2;80H│\x1b[0m\x1b[3;1H\x1b[2K\x1b[38;2;${rgb}m╰${'─'.repeat(78)}╯\x1b[0m`
    ]
    for (let r = 4; r <= 27; r++) {
      const [add, del] = [(r + f) % 5 === 0, (r + f) % 7 === 0]
      const [fr, fg, fb] = [160 + (rand() % 95), 160 + (rand() % 95), 170 + (rand() % 85)]
      const bg = add ? '20;50;32' : del ? '55;24;28' : '26;27;38'
      const st = r % 3 === 0 ? '1;' : r % 3 === 1 ? '3;' : ''
      p.push(
        `\x1b[${r};1H\x1b[2K\x1b[48;2;${bg}m\x1b[${st}38;2;${fr};${fg};${fb}m${add ? '+' : del ? '-' : ' '} ${String(r * 10 + f).padStart(4, ' ')} │ \x1b[38;2;${(fr + 40) & 255};${(fg + 20) & 255};255m${toks[(r + f) % toks.length]} \x1b[4;38;2;220;180;120m${toks[(r * 3 + f) % toks.length]}\x1b[24m \x1b[38;2;190;220;170m${toks[(r * 5 + f + 1) % toks.length]} fn_${r}(x=${f}, y=${r * 2}) => ${(f * 31 + r) & 0xffff}\x1b[0m`
      )
    }
    const pct = Math.min(100, Math.floor(((f + 1) / 200) * 100))
    const fill = Math.floor((pct * 30) / 100)
    p.push(
      `${f % 4 === 0 ? `\x1b]0;PodPilot Agent [${f + 1}/200]\x07` : ''}\x1b[29;1H\x1b[2K\x1b[48;2;36;40;59m\x1b[38;2;122;162;247m [${'█'.repeat(fill)}${'░'.repeat(30 - fill)}] ${String(pct).padStart(3, ' ')}% \x1b[38;2;158;206;106mOK\x1b[38;2;169;177;214m | 24-bit SGR + CUP + sync2026 | frame ${f + 1}\x1b[0m\x1b[28;${4 + (f % 40)}H\x1b[?25h\x1b[?2026l`
    )
    return Buffer.from(p.join(''), 'utf8')
  })
  const u32 = (n) => {
    const b = Buffer.alloc(4)
    b.writeUInt32LE(n, 0)
    return b
  }
  const framed = [u32(frames.length), ...frames.flatMap((fr) => [u32(fr.length), fr])]
  const sb = Array.from({ length: 10000 }, (_, i) =>
    Buffer.from(
      `\x1b[${31 + (i % 6)}m[${String(i).padStart(5, '0')}]\x1b[0m scrollback record alpha beta gamma delta epsilon zeta eta theta iota kappa val=${(i * 2654435761) >>> 0}\r\n`,
      'utf8'
    )
  )
  const data = [
    repeatToBytes(ascii, 1048576),
    repeatToBytes(ascii, 5242880),
    repeatToBytes(frames, 2097152),
    Buffer.concat(framed),
    Buffer.concat(sb)
  ]
  files.forEach((f, i) => writeFileSync(join(DATASETS_DIR, f), data[i]))
}
function ensureHostGhosttyBuild() {
  if (!existsSync(resolve(GHOSTTY_DIR, 'build.zig'))) {
    throw new Error(
      `Ghostty checkout missing at ${toRel(GHOSTTY_DIR)}. Run: node harmony/scripts/build-libghostty-vt.mjs`
    )
  }
  const reqZig = readMinZig()
  const zig = resolveZig(reqZig)
  if (!zig) {
    throw new Error(`zig >= ${reqZig} not found in PATH or mise. Install zig@${reqZig}.`)
  }
  const stamp = resolve(HOST_OUT_DIR, '.ghostty-commit')
  const commit = runQuiet('git', ['-C', GHOSTTY_DIR, 'rev-parse', 'HEAD'])
  const env = { ...process.env, ZIG_GLOBAL_CACHE_DIR: resolve(CACHE_DIR, 'zig-cache') }
  const stamped = existsSync(stamp) ? readFileSync(stamp, 'utf8').trim() : ''
  if (
    !existsSync(HOST_LIB) ||
    !existsSync(resolve(HOST_INCLUDE, 'ghostty/vt.h')) ||
    stamped !== commit
  ) {
    mkdirSync(HOST_OUT_DIR, { recursive: true })
    // Isolate host outputs under .cache/ghostty-vt/bench/ so arm64 HarmonyOS outputs stay intact.
    const zArgs = [
      ...zig.prefixArgs,
      'build',
      '-Demit-lib-vt=true',
      `-Doptimize=${GHOSTTY_OPTIMIZE_MODE}`,
      '--prefix',
      HOST_OUT_DIR,
      '--cache-dir',
      resolve(BENCH_DIR, 'zig-local-cache')
    ]
    execFileSync(zig.cmd, zArgs, { cwd: GHOSTTY_DIR, stdio: ['ignore', 'pipe', 'inherit'], env })
    writeFileSync(stamp, `${commit}\n`)
  }
  mkdirSync(BENCH_DIR, { recursive: true })
  if (
    !existsSync(BENCH_BIN) ||
    (existsSync(BENCH_C) ? readFileSync(BENCH_C, 'utf8') : '') !== BENCH_GHOSTTY_C
  ) {
    writeFileSync(BENCH_C, BENCH_GHOSTTY_C)
    const libs = platform() === 'darwin' ? ['-lc++'] : ['-lstdc++', '-lm', '-lpthread']
    const cArgs = ['-O2', '-I', HOST_INCLUDE, BENCH_C, HOST_LIB, ...libs, '-o', BENCH_BIN]
    const cc = whichBin('cc') || whichBin('clang')
    execFileSync(cc || zig.cmd, cc ? cArgs : [...zig.prefixArgs, 'cc', ...cArgs], {
      stdio: ['ignore', 'pipe', 'inherit'],
      env
    })
  }
  return { zigVersion: zig.version, zigSource: zig.source, commit }
}

const statsMs = (arr) => {
  const s = arr.toSorted((a, b) => a - b)
  const p95 = s[Math.min(s.length - 1, Math.floor(s.length * 0.95))]
  return {
    avg_ms: round(s.reduce((a, b) => a + b, 0) / s.length),
    p50_ms: round(s[Math.floor(s.length / 2)]),
    p95_ms: round(p95),
    max_ms: round(s.at(-1))
  }
}
const writeChunked = (term, str, simIpc, id) =>
  new Promise((done) => {
    for (let o = 0; o < str.length; o += 65536) {
      const raw = str.slice(o, o + 65536)
      const data = simIpc ? JSON.parse(JSON.stringify({ type: 'write', data: raw, id })).data : raw
      if (o + 65536 >= str.length) {
        term.write(data, done)
      } else {
        term.write(data)
      }
    }
  })
const mkTerm = (Terminal, rows = 24, scrollback = 10000) =>
  new Terminal({ cols: 80, rows, scrollback, allowProposedApi: true })
async function benchXtermTput(Terminal, buf, iterations, simIpc) {
  const str = buf.toString('utf8')
  const times = []
  for (let i = -2; i < iterations; i++) {
    const t = mkTerm(Terminal)
    const t0 = performance.now()
    await writeChunked(t, str, simIpc, i)
    if (i >= 0) {
      times.push(performance.now() - t0)
    }
    t.dispose()
  }
  const st = statsMs(times)
  const mb = buf.length / 1048576
  return {
    bytes: buf.length,
    iterations,
    ...st,
    mb_per_s_avg: round(mb / (st.avg_ms / 1000), 2),
    mb_per_s_p50: round(mb / (st.p50_ms / 1000), 2)
  }
}
async function benchXtermFrames(Terminal, frames, simIpc, batched = false) {
  const ms = []
  for (let r = -1; r < 5; r++) {
    const t = mkTerm(Terminal, 30)
    const t0 = performance.now()
    if (batched) {
      await new Promise((d) =>
        frames.forEach((f, i) => (i === frames.length - 1 ? t.write(f, d) : t.write(f)))
      )
      if (r >= 0) {
        ms.push(performance.now() - t0)
      }
    } else {
      for (let i = 0; i < frames.length; i++) {
        const f0 = performance.now()
        const data = simIpc
          ? JSON.parse(JSON.stringify({ type: 'write', data: frames[i], id: i })).data
          : frames[i]
        await new Promise((d) => t.write(data, d))
        if (r >= 0) {
          ms.push(performance.now() - f0)
        }
      }
    }
    t.dispose()
  }
  const st = statsMs(ms)
  if (!batched) {
    return { frames: frames.length, samples: ms.length, ...st }
  }
  const n = frames.length
  return {
    frames: n,
    rounds: 5,
    total_avg_ms: st.avg_ms,
    total_p50_ms: st.p50_ms,
    total_p95_ms: st.p95_ms,
    per_frame_avg_ms: round(st.avg_ms / n),
    per_frame_p50_ms: round(st.p50_ms / n)
  }
}
async function benchXtermSbResize(Terminal, buf, scrollback) {
  const str = buf.toString('utf8')
  const [fm, rm, pm] = [[], [], []]
  for (let it = -1; it < 5; it++) {
    const t = mkTerm(Terminal, 24, scrollback)
    const f0 = performance.now()
    await writeChunked(t, str, false, it)
    const fe = performance.now() - f0
    const r0 = performance.now()
    for (let c = 0; c < 50; c++) {
      const s0 = performance.now()
      t.resize(VIEWPORTS[c % 5][0], VIEWPORTS[c % 5][1])
      if (it >= 0) {
        pm.push(performance.now() - s0)
      }
    }
    if (it >= 0) {
      fm.push(fe)
      rm.push(performance.now() - r0)
    }
    t.dispose()
  }
  const [fs, rs, ps] = [statsMs(fm), statsMs(rm), statsMs(pm)]
  return {
    scrollback,
    feed_avg_ms: round(fs.avg_ms, 3),
    resize_50_avg_ms: round(rs.avg_ms, 3),
    resize_50_p50_ms: round(rs.p50_ms, 3),
    resize_50_p95_ms: round(rs.p95_ms, 3),
    single_resize_avg_ms: round(ps.avg_ms, 4),
    single_resize_p50_ms: round(ps.p50_ms, 4),
    single_resize_p95_ms: round(ps.p95_ms, 4)
  }
}
// Inline mirror of harmony/entry/src/main/ets/application/terminal-key-encoder.ts.
function benchXtermKeys() {
  const keys = 'up,0,0|down,0,0|c,1,0|f,0,1|enter,0,0|a,0,0|shiftTab,0,0|f5,0,0'
    .split('|')
    .map((s) => s.split(','))
  const map = { up: '\x1bOA', down: '\x1bOB', enter: '\r', shiftTab: '\x1b[Z', f5: '\x1b[15~' }
  let bytes = 0
  const t0 = performance.now()
  for (let i = 0; i < 100000; i++) {
    const [k, ctrl, alt] = keys[i & 7]
    const ch =
      ctrl === '1' ? String.fromCharCode(k.toUpperCase().charCodeAt(0) - 64) : (map[k] ?? k)
    bytes += (alt === '1' ? `\x1b${ch}` : ch).length
  }
  const ms = performance.now() - t0
  return {
    count: 100000,
    total_ms: round(ms, 3),
    ns_per_key: round((ms * 1e6) / 100000, 1),
    encoded_bytes: bytes,
    note: 'JS mirror of terminal-key-encoder.ts (no Kitty flags)'
  }
}
async function runXtermMem5x() {
  const xterm = resolveXterm()
  if (!xterm) {
    throw new Error('@xterm/headless is not installed.')
  }
  const [sb, a5] = ['scrollback_10k.bin', 'ascii_5m.bin'].map((n) =>
    readFileSync(join(DATASETS_DIR, n)).toString('utf8')
  )
  const make = async (i) => {
    const t = mkTerm(xterm.Terminal)
    await writeChunked(t, sb, false, i)
    await writeChunked(t, a5, false, i)
    return t
  }
  ;(await make(0)).dispose()
  globalThis.gc?.()
  const before = process.memoryUsage()
  const terms = []
  for (let i = 0; i < 5; i++) {
    terms.push(await make(i))
  }
  globalThis.gc?.()
  const after = process.memoryUsage()
  const kb = (n) => Math.round(n / 1024)
  console.log(
    JSON.stringify({
      engine: '@xterm/headless',
      retained_terminals: 5,
      scrollback: 10000,
      rss_before_kb: kb(before.rss),
      rss_after_kb: kb(after.rss),
      rss_per_term_kb: kb((after.rss - before.rss) / 5),
      heap_before_kb: kb(before.heapUsed),
      heap_after_kb: kb(after.heapUsed),
      heap_per_term_kb: kb((after.heapUsed - before.heapUsed) / 5)
    })
  )
  terms.forEach((t) => t.dispose())
}
async function runXtermBench({ Terminal, version }) {
  const [a1, a5, tui, frBuf, sb] = DATASET_NAMES.map((n) =>
    readFileSync(join(DATASETS_DIR, `${n}.bin`))
  )
  const frames = []
  for (let i = 0, o = 4, n = frBuf.readUInt32LE(0); i < n; i++) {
    const len = frBuf.readUInt32LE(o)
    frames.push(frBuf.subarray(o + 4, o + 4 + len).toString('utf8'))
    o += 4 + len
  }
  const results = {
    ascii_1m_64k_vt_only: await benchXtermTput(Terminal, a1, 10, false),
    ascii_1m_64k_with_json_ipc: await benchXtermTput(Terminal, a1, 10, true),
    ascii_5m_64k_vt_only: await benchXtermTput(Terminal, a5, 5, false),
    ascii_5m_64k_with_json_ipc: await benchXtermTput(Terminal, a5, 5, true),
    agent_tui_2m_64k_vt_only: await benchXtermTput(Terminal, tui, 5, false),
    agent_tui_2m_64k_with_json_ipc: await benchXtermTput(Terminal, tui, 5, true),
    agent_tui_frame_vt_only: await benchXtermFrames(Terminal, frames, false),
    agent_tui_frame_with_json_ipc: await benchXtermFrames(Terminal, frames, true),
    agent_tui_frame_batched_no_ack: await benchXtermFrames(Terminal, frames, false, true),
    scrollback_5k_resize_50: await benchXtermSbResize(Terminal, sb, 5000),
    scrollback_10k_resize_50: await benchXtermSbResize(Terminal, sb, 10000),
    key_encoding_100k: benchXtermKeys(),
    rss_end_kb: Math.round(process.memoryUsage().rss / 1024)
  }
  const mem = execFileSync(
    process.execPath,
    ['--expose-gc', resolve(import.meta.filename), '--internal-xterm-mem5x'],
    { encoding: 'utf8' }
  )
  return {
    engine: '@xterm/headless',
    version,
    node: process.version,
    results,
    memory_5x: JSON.parse(mem.trim())
  }
}

const pick = (obj, path) => {
  const v = path.split('.').reduce((c, k) => (c && typeof c === 'object' ? c[k] : null), obj)
  return typeof v === 'number' && Number.isFinite(v) ? v : null
}
const SPECS =
  '1 MiB ASCII p50 (VT)|results.ascii_1m_64k_vt_only.p50_ms|results.ascii_1m_64k_vt_only.p50_ms|ms;1 MiB ASCII p50 (RS vs IPC)|results.ascii_1m_64k_vt_plus_render_state.p50_ms|results.ascii_1m_64k_with_json_ipc.p50_ms|ms;5 MiB ASCII p50 (VT)|results.ascii_5m_64k_vt_only.p50_ms|results.ascii_5m_64k_vt_only.p50_ms|ms;2 MiB Agent TUI p50 (VT)|results.agent_tui_2m_64k_vt_only.p50_ms|results.agent_tui_2m_64k_vt_only.p50_ms|ms;Agent frame p50 (RS vs ack)|results.agent_tui_frame_vt_plus_render_state.p50_ms|results.agent_tui_frame_with_json_ipc.p50_ms|ms;Agent frame p50 (RS vs batch)|results.agent_tui_frame_vt_plus_render_state.p50_ms|results.agent_tui_frame_batched_no_ack.per_frame_p50_ms|ms;5k scrollback feed avg|results.scrollback_5k_resize_50.feed_avg_ms|results.scrollback_5k_resize_50.feed_avg_ms|ms;5k scrollback 50x resize p50|results.scrollback_5k_resize_50.resize_50_p50_ms|results.scrollback_5k_resize_50.resize_50_p50_ms|ms;10k scrollback feed avg|results.scrollback_10k_resize_50.feed_avg_ms|results.scrollback_10k_resize_50.feed_avg_ms|ms;10k scrollback 50x resize p50|results.scrollback_10k_resize_50.resize_50_p50_ms|results.scrollback_10k_resize_50.resize_50_p50_ms|ms;Key encoding 100k (ns/key)|results.key_encoding_100k.ns_per_key|results.key_encoding_100k.ns_per_key|ns;5-term RSS/term (KiB)|memory_5x.rss_per_term_kb|memory_5x.rss_per_term_kb|KiB'
    .split(';')
    .map((s) => s.split('|'))
const compareReports = (cur, base, failPct) => {
  const rows = SPECS.flatMap(([metric, gp]) => {
    const [cv, bv] = [pick(cur.ghostty, gp), pick(base.ghostty, gp)]
    const d = cv !== null && bv !== null && bv !== 0 ? ((cv - bv) / bv) * 100 : null
    return d === null
      ? []
      : [
          {
            metric,
            baseline: bv,
            current: cv,
            delta_pct: round(d, 2),
            speedup: round(bv / cv, 3),
            regressed: failPct !== null && d > failPct
          }
        ]
  })
  return {
    fail_regression_pct: failPct,
    regressed_count: rows.filter((r) => r.regressed).length,
    rows
  }
}
const buildH2H = (g, x) =>
  x
    ? SPECS.flatMap(([m, gp, xp, u]) =>
        pick(g, gp) > 0 && pick(x, xp) !== null
          ? [
              {
                metric: m,
                ghostty: pick(g, gp),
                xterm: pick(x, xp),
                unit: u,
                speedup_x: round(pick(x, xp) / pick(g, gp), 2)
              }
            ]
          : []
      )
    : []
const pad = (v, n) => String(v).padStart(n)
const formatTable = (rep) => {
  const out = [
    `libghostty-vt (${rep.ghostty.version}) host benchmark on ${rep.environment.platform}/${rep.environment.arch} (${rep.environment.cpu_model})`
  ]
  if (rep.head_to_head.length > 0) {
    out.push(
      '',
      'Metric                        |   Ghostty |     xterm | Speedup (x)',
      '------------------------------+-----------+-----------+------------'
    )
    rep.head_to_head.forEach((r) =>
      out.push(
        `${r.metric.padEnd(29)} | ${pad(`${r.ghostty} ${r.unit}`, 9)} | ${pad(`${r.xterm} ${r.unit}`, 9)} | ${pad(`${r.speedup_x}x`, 11)}`
      )
    )
  } else {
    const r = rep.ghostty.results
    out.push(
      '',
      `ascii_1m p50: ${r.ascii_1m_64k_vt_only.p50_ms} ms | ascii_5m p50: ${r.ascii_5m_64k_vt_only.p50_ms} ms | tui_2m p50: ${r.agent_tui_2m_64k_vt_only.p50_ms} ms | RSS/term: ${rep.ghostty.memory_5x.rss_per_term_kb} KiB`
    )
  }
  if (rep.comparison) {
    out.push(
      '',
      'Baseline Comparison (libghostty-vt)',
      'Metric                        |  Baseline |   Current |   Delta % | Status',
      '------------------------------+-----------+-----------+-----------+-------',
      ...rep.comparison.rows.map(
        (r) =>
          `${r.metric.padEnd(29)} | ${pad(r.baseline, 9)} | ${pad(r.current, 9)} | ${pad(`${r.delta_pct >= 0 ? '+' : ''}${r.delta_pct}%`, 9)} | ${r.regressed ? 'REGR' : 'OK'}`
      )
    )
  }
  return out.join('\n')
}
async function main() {
  const argv = process.argv.slice(2)
  if (argv.includes('--internal-xterm-mem5x')) {
    return runXtermMem5x()
  }
  const { flags } = parseCliArgs(argv)
  const skipXterm = Boolean(flags['skip-xterm'])
  const outPath = typeof flags.out === 'string' ? resolve(process.cwd(), flags.out) : ''
  const comparePath = typeof flags.compare === 'string' ? resolve(process.cwd(), flags.compare) : ''
  const failPct = flags['fail-regression'] === undefined ? null : Number(flags['fail-regression'])
  if (failPct !== null && (!Number.isFinite(failPct) || failPct < 0)) {
    throw new Error(`Invalid --fail-regression value: ${String(flags['fail-regression'])}`)
  }
  const xterm = skipXterm ? null : resolveXterm()
  if (flags['dry-run']) {
    const xVer = skipXterm ? 'skipped' : (xterm?.version ?? 'missing')
    const targetBinaries = {
      ghosttyHostLib: toRel(HOST_LIB),
      ghosttyBenchBin: toRel(BENCH_BIN),
      xtermHeadless: xVer
    }
    const options = {
      skipXterm,
      compare: flags.compare ?? null,
      out: flags.out ?? null,
      failRegressionPct: failPct
    }
    const plan = {
      dryRun: true,
      repoRoot: ROOT_DIR,
      ghosttyCacheDir: toRel(CACHE_DIR),
      ghosttyCheckoutPresent: existsSync(resolve(GHOSTTY_DIR, 'build.zig')),
      benchStagingDir: toRel(BENCH_DIR),
      datasetsDir: toRel(DATASETS_DIR),
      targetBinaries,
      zigRequiredVersion: readMinZig(),
      optimizeMode: GHOSTTY_OPTIMIZE_MODE,
      ghosttyTag: GHOSTTY_UPSTREAM_TAG,
      ghosttyCommit: GHOSTTY_UPSTREAM_COMMIT,
      workloads: WORKLOADS,
      options
    }
    console.log(JSON.stringify(plan, null, 2))
    return
  }
  if (!skipXterm && !xterm) {
    throw new Error('@xterm/headless is not installed. Re-run with --skip-xterm.')
  }
  const baseline = comparePath ? JSON.parse(readFileSync(comparePath, 'utf8')) : null
  ensureDatasets()
  const b = ensureHostGhosttyBuild()
  const runBin = (args) => JSON.parse(execFileSync(BENCH_BIN, args, { encoding: 'utf8' }).trim())
  const ghostty = {
    ...runBin([DATASETS_DIR, '--version', GHOSTTY_UPSTREAM_TAG]),
    commit: b.commit,
    zig_version: b.zigVersion,
    zig_source: b.zigSource,
    memory_5x: runBin([DATASETS_DIR, '--mem5x'])
  }
  const xtermResult = xterm ? await runXtermBench(xterm) : null
  const cList = cpus()
  const environment = {
    platform: platform(),
    arch: arch(),
    node: process.version,
    cpu_model: cList[0]?.model ?? 'unknown',
    cpu_count: cList.length
  }
  const report = {
    schema_version: 1,
    timestamp: new Date().toISOString(),
    environment,
    ghostty,
    xterm: xtermResult,
    head_to_head: buildH2H(ghostty, xtermResult)
  }
  if (baseline) {
    report.comparison = compareReports(report, baseline, failPct)
  }
  if (outPath) {
    mkdirSync(dirname(outPath), { recursive: true })
    writeFileSync(outPath, `${JSON.stringify(report, null, 2)}\n`)
  }
  console.log(flags.json ? JSON.stringify(report, null, 2) : formatTable(report))
  if (report.comparison?.regressed_count > 0) {
    process.exitCode = 1
  }
}
if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  main().catch((err) => {
    console.error(err instanceof Error ? err.message : String(err))
    process.exit(1)
  })
}
