import { ALL_WUKONG_EVENTS, WuKongEvent } from '../enums/WuKongEvent';
import { WuKongError } from '../errors/WuKongError';
import {
  ConnectListener,
  CustomEventListener,
  DisconnectListener,
  ErrorListener,
  EventListenerToken,
  MessageListener,
  ReconnectingListener,
  SendAckListener
} from '../listener/EventListener';
import { ConnectResult } from '../models/ConnectResult';
import { DisconnectInfo } from '../models/DisconnectInfo';
import { EventNotification } from '../models/EventNotification';
import { Message } from '../models/Message';
import { ReconnectingInfo } from '../models/ReconnectingInfo';
import { SendResult } from '../models/SendResult';
import { WuKongLogger } from './WuKongLogger';

interface ListenerBucket {
  remove(id: number): boolean;
  clear(): number;
  size(): number;
}

class TypedListenerBucket<T> implements ListenerBucket {
  private readonly listeners: Map<number, (payload: T) => void> = new Map<number, (payload: T) => void>();

  public add(id: number, listener: (payload: T) => void): void {
    this.listeners.set(id, listener);
  }

  public remove(id: number): boolean {
    return this.listeners.delete(id);
  }

  public clear(): number {
    const count = this.listeners.size;
    this.listeners.clear();
    return count;
  }

  public size(): number {
    return this.listeners.size;
  }

  public dispatch(payload: T, label: string, logger: WuKongLogger): void {
    const snapshot = Array.from(this.listeners.values());
    for (let i = 0; i < snapshot.length; i++) {
      try {
        snapshot[i](payload);
      } catch (_err) {
        logger.error(`${label} event listener threw an error`);
      }
    }
  }
}

/**
 * Strongly-typed event dispatcher with snapshot iteration and listener fault isolation.
 * Avoids `any`/`unknown` to satisfy ArkTS strict static typing.
 */
export class EventManager {
  private nextId: number = 1;
  private readonly logger: WuKongLogger;

  private readonly connectBucket: TypedListenerBucket<ConnectResult> = new TypedListenerBucket<ConnectResult>();
  private readonly disconnectBucket: TypedListenerBucket<DisconnectInfo> = new TypedListenerBucket<DisconnectInfo>();
  private readonly messageBucket: TypedListenerBucket<Message> = new TypedListenerBucket<Message>();
  private readonly customEventBucket: TypedListenerBucket<EventNotification> =
    new TypedListenerBucket<EventNotification>();
  private readonly errorBucket: TypedListenerBucket<WuKongError> = new TypedListenerBucket<WuKongError>();
  private readonly sendAckBucket: TypedListenerBucket<SendResult> = new TypedListenerBucket<SendResult>();
  private readonly reconnectingBucket: TypedListenerBucket<ReconnectingInfo> =
    new TypedListenerBucket<ReconnectingInfo>();
  private readonly buckets: Map<WuKongEvent, ListenerBucket> = new Map<WuKongEvent, ListenerBucket>();

  constructor(logger: WuKongLogger) {
    this.logger = logger;
    this.buckets.set(WuKongEvent.CONNECT, this.connectBucket);
    this.buckets.set(WuKongEvent.DISCONNECT, this.disconnectBucket);
    this.buckets.set(WuKongEvent.MESSAGE, this.messageBucket);
    this.buckets.set(WuKongEvent.CUSTOM_EVENT, this.customEventBucket);
    this.buckets.set(WuKongEvent.ERROR, this.errorBucket);
    this.buckets.set(WuKongEvent.SEND_ACK, this.sendAckBucket);
    this.buckets.set(WuKongEvent.RECONNECTING, this.reconnectingBucket);
  }

  public onConnect(listener: ConnectListener): EventListenerToken {
    const id = this.nextId++;
    this.connectBucket.add(id, listener);
    return new EventListenerToken(id, WuKongEvent.CONNECT);
  }

  public onDisconnect(listener: DisconnectListener): EventListenerToken {
    const id = this.nextId++;
    this.disconnectBucket.add(id, listener);
    return new EventListenerToken(id, WuKongEvent.DISCONNECT);
  }

  public onMessage(listener: MessageListener): EventListenerToken {
    const id = this.nextId++;
    this.messageBucket.add(id, listener);
    return new EventListenerToken(id, WuKongEvent.MESSAGE);
  }

  public onCustomEvent(listener: CustomEventListener): EventListenerToken {
    const id = this.nextId++;
    this.customEventBucket.add(id, listener);
    return new EventListenerToken(id, WuKongEvent.CUSTOM_EVENT);
  }

  public onError(listener: ErrorListener): EventListenerToken {
    const id = this.nextId++;
    this.errorBucket.add(id, listener);
    return new EventListenerToken(id, WuKongEvent.ERROR);
  }

  public onSendAck(listener: SendAckListener): EventListenerToken {
    const id = this.nextId++;
    this.sendAckBucket.add(id, listener);
    return new EventListenerToken(id, WuKongEvent.SEND_ACK);
  }

  public onReconnecting(listener: ReconnectingListener): EventListenerToken {
    const id = this.nextId++;
    this.reconnectingBucket.add(id, listener);
    return new EventListenerToken(id, WuKongEvent.RECONNECTING);
  }

  public removeListener(token: EventListenerToken): boolean {
    const bucket = this.buckets.get(token.event);
    return bucket !== undefined ? bucket.remove(token.id) : false;
  }

  public removeAllListeners(event?: WuKongEvent): number {
    if (event === undefined) {
      let total = 0;
      for (let i = 0; i < ALL_WUKONG_EVENTS.length; i++) {
        total += this.removeAllListeners(ALL_WUKONG_EVENTS[i]);
      }
      return total;
    }
    const bucket = this.buckets.get(event);
    return bucket !== undefined ? bucket.clear() : 0;
  }

  public getListenerCount(event: WuKongEvent): number {
    const bucket = this.buckets.get(event);
    return bucket !== undefined ? bucket.size() : 0;
  }

  public getTotalListenerCount(): number {
    let total = 0;
    for (let i = 0; i < ALL_WUKONG_EVENTS.length; i++) {
      total += this.getListenerCount(ALL_WUKONG_EVENTS[i]);
    }
    return total;
  }

  public emitConnect(result: ConnectResult): void {
    this.connectBucket.dispatch(result, 'Connect', this.logger);
  }

  public emitDisconnect(info: DisconnectInfo): void {
    this.disconnectBucket.dispatch(info, 'Disconnect', this.logger);
  }

  public emitMessage(message: Message): void {
    this.messageBucket.dispatch(message, 'Message', this.logger);
  }

  public emitCustomEvent(event: EventNotification): void {
    this.customEventBucket.dispatch(event, 'CustomEvent', this.logger);
  }

  public emitError(error: WuKongError): void {
    this.errorBucket.dispatch(error, 'Error', this.logger);
  }

  public emitSendAck(result: SendResult): void {
    this.sendAckBucket.dispatch(result, 'SendAck', this.logger);
  }

  public emitReconnecting(info: ReconnectingInfo): void {
    this.reconnectingBucket.dispatch(info, 'Reconnecting', this.logger);
  }
}
