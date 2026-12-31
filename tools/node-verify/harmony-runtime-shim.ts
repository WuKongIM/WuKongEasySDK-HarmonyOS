import type { PlatformRuntime } from '../../easysdk/src/main/ets/internal/platform/PlatformAdapter.ets';
import { createNodePlatformRuntime } from './node-platform-adapter';

/**
 * Node.js runtime substitute for HarmonyPlatformAdapter.ets during Vitest runs.
 * Real HarmonyOS execution uses `easysdk/src/main/ets/internal/platform/HarmonyPlatformAdapter.ets`.
 */
export function createHarmonyPlatformRuntime(): PlatformRuntime {
  return createNodePlatformRuntime();
}
