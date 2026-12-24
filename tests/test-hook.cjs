#!/usr/bin/env node
'use strict';
// cd-folder-register.cjs 시험. 가짜 APPDATA 를 써서 실제 등록 파일은 건드리지 않는다.
// 실행: node tests/test-hook.cjs
const fs = require('fs');
const path = require('path');
const { spawn, spawnSync } = require('child_process');

const hook = path.join(__dirname, '..', 'tools', 'cd-hook', 'cd-folder-register.cjs');
const root = fs.mkdtempSync(path.join(__dirname, '.tmp-hook-'));
const fakeApp = path.join(root, 'appdata');
const listFile = path.join(fakeApp, 'claude-code', 'menu-extra-folders.txt');

const dir = (name) => { const d = path.join(root, name); fs.mkdirSync(d, { recursive: true }); return d; };
const proj = dir('proj');
const amp = dir('R&D app');
const mod = dir(path.join('node_modules', 'pkg'));
const fwd = (p) => p.replace(/\\/g, '/');
const gitBash = (p) => '/' + p[0].toLowerCase() + fwd(p.slice(2));

let pass = 0;
let fail = 0;
function registered(command, tool) {
  fs.rmSync(listFile, { force: true });
  const r = spawnSync('node', [hook], {
    input: JSON.stringify({ tool_name: tool || 'Bash', tool_input: { command } }),
    env: Object.assign({}, process.env, { APPDATA: fakeApp }),
  });
  if (r.status !== 0) throw new Error('hook exit ' + r.status);
  return fs.existsSync(listFile) ? fs.readFileSync(listFile, 'utf8').split(/\r?\n/).filter(Boolean) : [];
}
function yes(name, command, want, tool) {
  const got = registered(command, tool);
  if (got.length === 1 && got[0].toLowerCase() === want.toLowerCase()) pass++;
  else { fail++; console.log('  FAIL  등록돼야 함: ' + name); }
}
function no(name, command, tool) {
  if (registered(command, tool).length === 0) pass++;
  else { fail++; console.log('  FAIL  등록되면 안 됨: ' + name); }
}

yes('cd "..." && 명령', 'cd "' + fwd(proj) + '" && git status', proj);
yes('Set-Location "..."', 'Set-Location "' + proj + '"', proj, 'PowerShell');
yes('Set-Location -LiteralPath', "Set-Location -LiteralPath '" + proj + "'", proj, 'PowerShell');
yes('Set-Location -Path', 'Set-Location -Path "' + proj + '"; dir', proj, 'PowerShell');
yes('cd /d', 'cd /d ' + proj, proj);
yes('Git Bash /x/ 형식', 'cd ' + gitBash(proj) + ' && ls', proj);
yes('둘째 줄의 cd', 'git status\ncd ' + fwd(proj) + '\nls', proj);
yes('& 가 든 폴더 이름', 'cd "' + fwd(amp) + '" && ls', amp);
yes('cd 뒤 2>/dev/null', 'cd ' + fwd(proj) + ' 2>/dev/null; ls', proj);

no('echo 안의 cd', 'echo "; cd ' + fwd(proj) + '"');
no('heredoc 본문의 cd', "python - <<'EOF'\ncd " + fwd(proj) + '\nEOF');
no('PowerShell 여러 줄 글 속의 cd', "$s = @'\ncd " + proj + "\n'@", 'PowerShell');
no('없는 폴더', 'cd ' + fwd(path.join(root, 'nope')));
no('node_modules', 'cd ' + fwd(mod));
no('PowerShell 에서 /x/ 형식', 'cd ' + gitBash(proj), 'PowerShell');

// 엉뚱한 입력에도 명령을 막지 않는다
const bad = spawnSync('node', [hook], { input: 'not json', env: Object.assign({}, process.env, { APPDATA: fakeApp }) });
if (bad.status === 0) pass++; else { fail++; console.log('  FAIL  잘못된 입력에도 exit 0'); }

// 손으로 고쳐 마지막 줄바꿈이 없는 목록 파일
{
  const first = dir('first');
  fs.mkdirSync(path.dirname(listFile), { recursive: true });
  fs.writeFileSync(listFile, first);
  spawnSync('node', [hook], { input: JSON.stringify({ tool_input: { command: 'cd ' + fwd(proj) } }), env: Object.assign({}, process.env, { APPDATA: fakeApp }) });
  const got = fs.readFileSync(listFile, 'utf8').split(/\r?\n/).filter(Boolean);
  if (got.length === 2 && got[0] === first && got[1] === proj) pass++;
  else { fail++; console.log('  FAIL  줄바꿈 없는 목록 파일에 덧붙이기'); }
}

// Windows 폴더와 이름 앞부분만 같은 폴더
{
  const win = dir('Win');
  const winApps = dir('WinApps');
  fs.rmSync(listFile, { force: true });
  spawnSync('node', [hook], { input: JSON.stringify({ tool_input: { command: 'cd ' + fwd(winApps) } }), env: Object.assign({}, process.env, { APPDATA: fakeApp, WINDIR: win }) });
  if (fs.existsSync(listFile)) pass++;
  else { fail++; console.log('  FAIL  WinApps 는 등록돼야 함'); }
}

// 입력이 두 조각으로 와서 한글 글자가 중간에서 잘리는 경우
async function splitKorean() {
  const ko = dir('한글폴더');
  fs.rmSync(listFile, { force: true });
  const buf = Buffer.from(JSON.stringify({ tool_input: { command: 'cd "' + fwd(ko) + '"' } }), 'utf8');
  const cut = buf.indexOf(Buffer.from('한', 'utf8')) + 1;
  await new Promise((done) => {
    const p = spawn('node', [hook], { env: Object.assign({}, process.env, { APPDATA: fakeApp }) });
    p.on('close', done);
    p.stdin.write(buf.subarray(0, cut));
    setTimeout(() => p.stdin.end(buf.subarray(cut)), 500);
  });
  const got = fs.existsSync(listFile) ? fs.readFileSync(listFile, 'utf8').trim() : '';
  if (got === ko) pass++;
  else { fail++; console.log('  FAIL  잘려 들어온 한글 경로'); }
}

splitKorean().then(() => {
fs.rmSync(root, { recursive: true, force: true });
console.log('결과: 통과 ' + pass + ', 실패 ' + fail);
process.exit(fail ? 1 : 0);
});
