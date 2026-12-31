import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const rootDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(rootDir, '../..');
const stageDir = mkdtempSync(path.join(os.tmpdir(), 'wk-harmony-tsc-'));

function copyAndConvertEts(srcDir, dstDir) {
  mkdirSync(dstDir, { recursive: true });
  for (const entry of readdirSync(srcDir)) {
    const src = path.join(srcDir, entry);
    const st = statSync(src);
    if (st.isDirectory()) {
      copyAndConvertEts(src, path.join(dstDir, entry));
    } else if (entry.endsWith('.ets')) {
      const dst = path.join(dstDir, entry.replace(/\.ets$/, '.ts'));
      const content = readFileSync(src, 'utf8').replace(/\.ets(['"])/g, '.ts$1');
      writeFileSync(dst, content, 'utf8');
    } else if (entry.endsWith('.ts') || entry.endsWith('.d.ts')) {
      const dst = path.join(dstDir, entry);
      const content = readFileSync(src, 'utf8').replace(/\.ets(['"])/g, '$1');
      writeFileSync(dst, content, 'utf8');
    }
  }
}

try {
  copyAndConvertEts(path.join(repoRoot, 'easysdk/src/main/ets'), path.join(stageDir, 'easysdk/src/main/ets'));
  writeFileSync(
    path.join(stageDir, 'easysdk/Index.ts'),
    readFileSync(path.join(repoRoot, 'easysdk/Index.ets'), 'utf8'),
    'utf8'
  );
  copyAndConvertEts(path.join(repoRoot, 'entry/src/main/ets/stream'), path.join(stageDir, 'entry/src/main/ets/stream'));
  copyAndConvertEts(path.join(rootDir, 'harmony-kit-stubs'), path.join(stageDir, 'tools/node-verify/harmony-kit-stubs'));
  copyAndConvertEts(path.join(rootDir, 'tests'), path.join(stageDir, 'tools/node-verify/tests'));
  mkdirSync(path.join(stageDir, 'tools/node-verify'), { recursive: true });
  for (const f of ['node-platform-adapter.ts', 'mock-platform-adapter.ts', 'harmony-runtime-shim.ts']) {
    const content = readFileSync(path.join(rootDir, f), 'utf8').replace(/\.ets(['"])/g, '$1');
    writeFileSync(path.join(stageDir, 'tools/node-verify', f), content, 'utf8');
  }

  // Add global HarmonyOS timer declarations (setTimeout returns number in ArkTS).
  writeFileSync(
    path.join(stageDir, 'tools/node-verify/harmony-kit-stubs/harmony-globals.d.ts'),
    `declare function setTimeout(handler: () => void, timeout?: number): number;
declare function clearTimeout(id?: number): void;
declare function setInterval(handler: () => void, timeout?: number): number;
declare function clearInterval(id?: number): void;
`,
    'utf8'
  );

  const sdkTsconfig = {
    compilerOptions: {
      target: 'ES2022',
      module: 'ESNext',
      moduleResolution: 'Bundler',
      strict: true,
      noImplicitAny: true,
      noEmit: true,
      skipLibCheck: true,
      types: [],
      baseUrl: stageDir,
      paths: {
        '@wukongim/easysdk': ['easysdk/Index.ts']
      }
    },
    include: [
      'tools/node-verify/harmony-kit-stubs/**/*.d.ts',
      'easysdk/Index.ts',
      'easysdk/src/main/ets/**/*.ts',
      'entry/src/main/ets/stream/**/*.ts'
    ]
  };
  writeFileSync(path.join(stageDir, 'tsconfig.sdk.json'), JSON.stringify(sdkTsconfig, null, 2), 'utf8');

  const testsTsconfig = {
    compilerOptions: {
      target: 'ES2022',
      module: 'ESNext',
      moduleResolution: 'Bundler',
      strict: true,
      noImplicitAny: true,
      noEmit: true,
      skipLibCheck: true,
      baseUrl: stageDir,
      paths: {
        '@wukongim/easysdk': ['easysdk/Index.ts'],
        'vitest': [path.join(rootDir, 'node_modules/vitest')],
        'ws': [path.join(rootDir, 'node_modules/@types/ws')]
      },
      typeRoots: [
        path.join(rootDir, 'node_modules/@types'),
        path.join(stageDir, 'tools/node-verify/harmony-kit-stubs')
      ]
    },
    include: [
      'tools/node-verify/harmony-kit-stubs/harmony-kits.d.ts',
      'tools/node-verify/*.ts',
      'tools/node-verify/tests/**/*.ts'
    ],
    exclude: [
      'easysdk/src/main/ets/internal/platform/HarmonyPlatformAdapter.ts'
    ]
  };
  writeFileSync(path.join(stageDir, 'tsconfig.tests.json'), JSON.stringify(testsTsconfig, null, 2), 'utf8');

  const tscBin = path.join(rootDir, 'node_modules/.bin/tsc');
  execFileSync(tscBin, ['-p', path.join(stageDir, 'tsconfig.sdk.json'), '--noEmit'], { stdio: 'inherit' });
  // Swap HarmonyPlatformAdapter with Node shim when checking Node-typed tests.
  writeFileSync(
    path.join(stageDir, 'easysdk/src/main/ets/internal/platform/HarmonyPlatformAdapter.ts'),
    `import type { PlatformRuntime } from './PlatformAdapter';
import { createNodePlatformRuntime } from '../../../../../../tools/node-verify/node-platform-adapter';
export function createHarmonyPlatformRuntime(): PlatformRuntime { return createNodePlatformRuntime(); }
`,
    'utf8'
  );
  execFileSync(tscBin, ['-p', path.join(stageDir, 'tsconfig.tests.json'), '--noEmit'], { stdio: 'inherit' });
  console.log('Strict TypeScript typecheck PASSED across all .ets SDK/StreamTimeline files and tests.');
} finally {
  rmSync(stageDir, { recursive: true, force: true });
}
