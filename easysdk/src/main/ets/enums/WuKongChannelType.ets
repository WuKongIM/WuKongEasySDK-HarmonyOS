/**
 * Channel types defined by the WuKongIM protocol.
 * Mirrors server-side `pkg/protocol/frame` ChannelType values.
 */
export enum WuKongChannelType {
  /** Direct 1-to-1 personal channel */
  PERSON = 1,
  /** Group chat channel */
  GROUP = 2,
  /** Legacy customer service channel (prefer VISITORS for new integrations) */
  CUSTOMER_SERVICE = 3,
  /** Community channel */
  COMMUNITY = 4,
  /** Community topic channel */
  COMMUNITY_TOPIC = 5,
  /** Info channel with temporary subscribers */
  INFO = 6,
  /** Data channel */
  DATA = 7,
  /** Temporary channel */
  TEMP = 8,
  /** Live room channel (does not save recent conversation list) */
  LIVE = 9,
  /** Visitors customer support channel */
  VISITORS = 10,
  /** Direct 1-to-1 AI Agent channel */
  AGENT = 11,
  /** Multi-Agent collaboration group channel */
  AGENT_GROUP = 12,
  /** Derived message thread channel */
  THREAD = 13
}
