/**
 * Device category flags in the WuKongIM protocol.
 * The token registered via `/user/token` on the trusted backend must match this value.
 */
export enum WuKongDeviceFlag {
  /** Mobile / HarmonyOS App client (default, wire value: 0) */
  APP = 0,
  /** Web browser client (wire value: 1) */
  WEB = 1,
  /** PC / Desktop / 2-in-1 client (wire value: 2) */
  PC = 2,
  /** System identity (wire value: 99) */
  SYSTEM = 99
}
