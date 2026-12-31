import { describe, expect, it } from 'vitest';
import { EventNotification } from '@wukongim/easysdk';
import { StreamTimeline } from '../../../entry/src/main/ets/stream/StreamTimeline.ets';
import { NodeCodecAdapter } from '../node-platform-adapter';

const codec = new NodeCodecAdapter();

function makeEvent(
  id: string,
  type: string,
  data: Record<string, Object>
): EventNotification {
  return new EventNotification({
    id,
    type,
    timestamp: Date.now(),
    data
  });
}

describe('StreamTimeline UTF-8 byte-offset projection', () => {
  it('merges multi-byte UTF-8 and emoji deltas by UTF-8 byte offset and deduplicates event IDs', () => {
    const timeline = new StreamTimeline('room-1', codec, 2);

    // "你好🙂" = 3 + 3 + 4 = 10 UTF-8 bytes (while UTF-16 length is 4)
    timeline.applyEvent(
      makeEvent('e1', 'stream.open', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r1',
        message_seq: 10,
        payload: { kind: 'text' }
      })
    );
    timeline.applyEvent(
      makeEvent('e2', 'stream.delta', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r1',
        text_offset: 0,
        payload: { kind: 'text', delta: '你好🙂' }
      })
    );
    // Duplicate event ID ignored
    timeline.applyEvent(
      makeEvent('e2', 'stream.delta', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r1',
        text_offset: 0,
        payload: { kind: 'text', delta: '你好🙂' }
      })
    );
    // Overlapping delta starting at byte 6 ("🙂世界" -> "🙂" bytes 6..9 already covered, append "世界")
    timeline.applyEvent(
      makeEvent('e3', 'stream.delta', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r1',
        text_offset: 6,
        payload: { kind: 'text', delta: '🙂世界' }
      })
    );
    // Finish on reserved lane (no event_key='main')
    timeline.applyEvent(
      makeEvent('e4', 'stream.finish', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: '__finish__',
        client_msg_no: 'r1',
        payload: { snapshot: { kind: 'text', text: '你好🙂世界' } }
      })
    );

    const rows = timeline.getRows();
    expect(rows.length).toBe(1);
    expect(rows[0].text).toBe('你好🙂世界');
    expect(rows[0].status).toBe('完成');
    expect(rows[0].finished).toBe(true);
  });

  it('preserves terminal cancelled state when late finish arrives and restores from /channel/messagesync', () => {
    const timeline = new StreamTimeline('room-1', codec, 2);
    timeline.applyEvent(
      makeEvent('c1', 'stream.cancel', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r-cancel',
        message_seq: 11,
        payload: { snapshot: { kind: 'text', text: '部分回复' } }
      })
    );
    timeline.applyEvent(
      makeEvent('c2', 'stream.finish', {
        channel_id: 'room-1',
        channel_type: 2,
        client_msg_no: 'r-cancel',
        payload: { snapshot: { kind: 'text', text: '不应覆盖取消态的文本' } }
      })
    );
    expect(timeline.getRows()[0].status).toBe('已取消');
    expect(timeline.getRows()[0].text).toBe('部分回复');

    // Restore from full history response
    timeline.restore({
      messages: [
        {
          client_msg_no: 'q1',
          message_seq: 1,
          setting: 0,
          payload: Buffer.from(JSON.stringify({ type: 1, content: '问一个问题' })).toString('base64')
        },
        {
          client_msg_no: 'a1',
          message_seq: 2,
          setting: 2,
          event_meta: {
            completed: true,
            events: [
              {
                event_key: 'main',
                status: 'closed',
                snapshot: { kind: 'text', text: '恢复的完整回答🙂' }
              }
            ]
          }
        }
      ]
    });

    const restored = timeline.getRows();
    expect(restored.length).toBe(2);
    expect(restored[0].user).toBe(true);
    expect(restored[0].text).toBe('问一个问题');
    expect(restored[1].user).toBe(false);
    expect(restored[1].text).toBe('恢复的完整回答🙂');
    expect(restored[1].status).toBe('完成');
  });

  it('refuses offset-less delta across an active gap and clears gap state after stream.snapshot', () => {
    const timeline = new StreamTimeline('room-1', codec, 2);
    timeline.applyEvent(
      makeEvent('g1', 'stream.delta', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r-gap',
        message_seq: 20,
        text_offset: 0,
        payload: { kind: 'text', delta: 'Hi' }
      })
    );
    // Out-of-order offset > 2 enters gap state
    timeline.applyEvent(
      makeEvent('g2', 'stream.delta', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r-gap',
        text_offset: 99,
        payload: { kind: 'text', delta: 'skipped' }
      })
    );
    expect(timeline.getRows()[0].status).toBe('增量中断，等待快照');

    // Delta without text_offset must NOT append across the active gap
    timeline.applyEvent(
      makeEvent('g3', 'stream.delta', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r-gap',
        payload: { kind: 'text', delta: 'corrupt' }
      })
    );
    expect(timeline.getRows()[0].text).toBe('Hi');
    expect(timeline.getRows()[0].status).toBe('增量中断，等待快照');

    // Authoritative stream.snapshot heals the gap and restores GENERATING
    timeline.applyEvent(
      makeEvent('g4', 'stream.snapshot', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r-gap',
        payload: { snapshot: { kind: 'text', text: 'Hi there' } }
      })
    );
    expect(timeline.getRows()[0].text).toBe('Hi there');
    expect(timeline.getRows()[0].status).toBe('生成中');

    // Subsequent delta merges cleanly after snapshot recovery
    timeline.applyEvent(
      makeEvent('g5', 'stream.delta', {
        channel_id: 'room-1',
        channel_type: 2,
        event_key: 'main',
        client_msg_no: 'r-gap',
        text_offset: 8,
        payload: { kind: 'text', delta: '!' }
      })
    );
    expect(timeline.getRows()[0].text).toBe('Hi there!');
  });
});
