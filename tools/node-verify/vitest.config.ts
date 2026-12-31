import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { transformWithEsbuild } from 'vite';
import { defineConfig } from 'vitest/config';

const rootDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(rootDir, '../..');

function etsResolverPlugin() {
  return {
    name: 'harmony-ets-resolver',
    enforce: 'pre' as const,
    resolveId(source: string, importer?: string) {
      if (source === '@wukongim/easysdk') {
        return path.join(repoRoot, 'easysdk/Index.ets');
      }
      if (source.endsWith('HarmonyPlatformAdapter') || source.endsWith('HarmonyPlatformAdapter.ets')) {
        return path.join(rootDir, 'harmony-runtime-shim.ts');
      }
      if (importer && (source.startsWith('./') || source.startsWith('../'))) {
        const base = path.resolve(path.dirname(importer), source);
        if (existsSync(`${base}.ets`)) {
          return `${base}.ets`;
        }
        if (existsSync(path.join(base, 'Index.ets'))) {
          return path.join(base, 'Index.ets');
        }
      }
      return null;
    },
    async transform(code: string, id: string) {
      if (id.endsWith('.ets')) {
        return transformWithEsbuild(code, id, { loader: 'ts', target: 'es2022' });
      }
      return null;
    }
  };
}

export default defineConfig({
  plugins: [etsResolverPlugin()],
  resolve: {
    extensions: ['.ets', '.ts', '.mts', '.js', '.mjs', '.json']
  },
  test: {
    environment: 'node',
    testTimeout: 30000
  }
});
