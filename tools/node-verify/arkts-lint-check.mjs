import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(scriptDir, '../..');

function collectEtsFiles(dir) {
  const results = [];
  for (const entry of readdirSync(dir)) {
    const full = path.join(dir, entry);
    const st = statSync(full);
    if (st.isDirectory()) {
      results.push(...collectEtsFiles(full));
    } else if (entry.endsWith('.ets')) {
      results.push(full);
    }
  }
  return results;
}

const files = [
  path.join(repoRoot, 'easysdk/Index.ets'),
  ...collectEtsFiles(path.join(repoRoot, 'easysdk/src/main/ets')),
  ...collectEtsFiles(path.join(repoRoot, 'entry/src/main/ets'))
];

const rules = [
  { name: 'arkts-no-any', regex: /:\s*any\b|\bas\s+any\b|<any>/g },
  { name: 'arkts-no-unknown', regex: /:\s*unknown\b|\bas\s+unknown\b|<unknown>/g },
  { name: 'arkts-no-in-operator', regex: /['"`][A-Za-z0-9_]+['"`]\s+in\s+/g },
  { name: 'arkts-no-object-assign', regex: /\bObject\.assign\s*\(/g },
  { name: 'arkts-no-globalthis', regex: /\bglobalThis\b/g },
  { name: 'arkts-no-func-bind-call-apply', regex: /\.\b(?:bind|apply|call)\s*\(/g },
  { name: 'arkts-no-obj-spread', regex: /\{\s*\.\.\.[A-Za-z0-9_]/g },
  { name: 'arkts-no-console-raw-secrets', regex: /console\.(?:log|debug|info|warn|error)\s*\(/g }
];

let failures = 0;

for (const file of files) {
  const rel = path.relative(repoRoot, file);
  const content = readFileSync(file, 'utf8');
  const stripped = content
    .replace(/\/\*[\s\S]*?\*\//g, '')
    .replace(/\/\/[^\n]*/g, '');

  for (const rule of rules) {
    rule.regex.lastIndex = 0;
    const match = rule.regex.exec(stripped);
    if (match) {
      const line = stripped.slice(0, match.index).split('\n').length;
      console.error(`[FAIL] ${rel}:${line} violated ${rule.name}: ${match[0]}`);
      failures++;
    }
  }
}

if (failures > 0) {
  console.error(`ArkTS strict lint check failed with ${failures} violation(s).`);
  process.exit(1);
}

console.log(`ArkTS strict lint check PASSED across ${files.length} .ets files.`);
