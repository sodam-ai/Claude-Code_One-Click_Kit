#!/usr/bin/env node
'use strict';
// cd-folder-register.cjs 시험. 가짜 APPDATA 를 써서 실제 등록 파일은 건드리지 않는다.
// 실행: node tests/test-hook.cjs
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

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

fs.rmSync(root, { recursive: true, force: true });
console.log('결과: 통과 ' + pass + ', 실패 ' + fail);
process.exit(fail ? 1 : 0);
