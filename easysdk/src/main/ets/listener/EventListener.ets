import { WuKongEvent } from '../enums/WuKongEvent';
import { WuKongError } from '../errors/WuKongError';
import { ConnectResult } from '../models/ConnectResult';
import { DisconnectInfo } from '../models/DisconnectInfo';
import { EventNotification } from '../models/EventNotification';
import { Message } from '../models/Message';
import { ReconnectingInfo } from '../models/ReconnectingInfo';
import { SendResult } from '../models/SendResult';

export type ConnectListener = (result: ConnectResult) => void;
export type DisconnectListener = (info: DisconnectInfo) => void;
export type MessageListener = (message: Message) => void;
export type CustomEventListener = (event: EventNotification) => void;
export type ErrorListener = (error: WuKongError) => void;
export type SendAckListener = (result: SendResult) => void;
export type ReconnectingListener = (info: ReconnectingInfo) => void;

/**
 * Opaque subscription handle returned by `onConnect`, `onMessage`, `onCustomEvent`, etc.
 * Pass it to `sdk.removeListener(token)` during page teardown to prevent duplicate callbacks.
 */
export class EventListenerToken {
  public readonly id: number;
  public readonly event: WuKongEvent;

  constructor(id: number, event: WuKongEvent) {
    this.id = id;
    this.event = event;
  }

  public toString(): string {
    return `EventListenerToken(id=${this.id}, event=${this.event})`;
  }
}
