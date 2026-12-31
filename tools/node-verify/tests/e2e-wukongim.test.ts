import { ChildProcess, spawn } from 'node:child_process';
import { existsSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import {
  EventNotification,
  Message,
  MessagePayload,
  MessageSetting,
  SendOptions,
  WuKongAuthenticationError,
  WuKongChannelType,
  WuKongConfig,
  WuKongDeviceFlag,
  WuKongEasySDK,
  WuKongReasonCode
} from '@wukongim/easysdk';
import { StreamTimeline } from '../../../entry/src/main/ets/stream/StreamTimeline.ets';
import { createNodePlatformRuntime, NodeCodecAdapter } from '../node-platform-adapter';

async function getFreePort(): Promise<number> {
  return new Promise<number>((resolve, reject) => {
    const srv = net.createServer();
    srv.unref();
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address();
      if (addr && typeof addr === 'object') {
        const port = addr.port;
        srv.close(() => resolve(port));
      } else {
        reject(new Error('Failed to allocate port'));
      }
    });
  });
}

async function waitForReady(apiUrl: string, timeoutMs = 45000): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const resp = await fetch(`${apiUrl}/readyz`);
      if (resp.ok) {
        return;
      }
    } catch {
      // Server still booting
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error(`WuKongIM server did not become ready at ${apiUrl}/readyz within ${timeoutMs}ms`);
}

async function postJson(url: string, body: Record<string, Object>): Promise<Record<string, Object>> {
  const resp = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });
  if (!resp.ok) {
    throw new Error(`HTTP ${resp.status} for ${url}: ${await resp.text()}`);
  }
  const text = await resp.text();
  return text.trim().length > 0 ? (JSON.parse(text) as Record<string, Object>) : {};
}

describe('Live E2E against real local WuKongIM 256-slot single-node cluster', () => {
  let proc: ChildProcess | null = null;
  let dataDir = '';
  let apiUrl = '';
  let wsUrl = '';
  const serverLogs: Array<string> = [];

  beforeAll(async () => {
    const repo = process.env['WUKONGIM_REPO'] ?? path.resolve(process.cwd(), '../../../WuKongIM');
    const [clusterPort, apiPort, tcpPort, wsPort, managerPort, mqttPort] = await Promise.all([
      getFreePort(),
      getFreePort(),
      getFreePort(),
      getFreePort(),
      getFreePort(),
      getFreePort()
    ]);

    dataDir = mkdtempSync(path.join(os.tmpdir(), 'wk-harmony-e2e-'));
    apiUrl = `http://127.0.0.1:${apiPort}`;
    wsUrl = `ws://127.0.0.1:${wsPort}`;

    const configPath = path.join(dataDir, 'wukongim.toml');
    writeFileSync(
      configPath,
      `[node]
id = 1
data_dir = ${JSON.stringify(path.join(dataDir, 'data'))}

[cluster]
listen_addr = "127.0.0.1:${clusterPort}"
nodes = [{ id = 1, addr = "127.0.0.1:${clusterPort}" }]
hash_slot_count = 256
initial_slot_count = 12
slot_replica_n = 1

[api]
listen_addr = "127.0.0.1:${apiPort}"
external_tcp_addr = "127.0.0.1:${tcpPort}"
external_ws_addr = "ws://127.0.0.1:${wsPort}"

[manager]
listen_addr = "127.0.0.1:${managerPort}"
auth_on = false

[mqtt]
listen_addr = "127.0.0.1:${mqttPort}"

[gateway]
listeners = [
  { name = "tcp-wkproto", network = "tcp", address = "127.0.0.1:${tcpPort}", transport = "gnet", protocol = "wkproto" },
  { name = "ws-gateway", network = "websocket", address = "127.0.0.1:${wsPort}", transport = "gnet", protocol = "wsmux" }
]
`,
      'utf8'
    );

    const binPath = process.env['WUKONGIM_BIN'];
    if (binPath && existsSync(binPath)) {
      proc = spawn(binPath, ['-config', configPath], {
        cwd: dataDir,
        env: { ...process.env },
        stdio: ['ignore', 'pipe', 'pipe']
      });
    } else {
      proc = spawn('go', ['run', './cmd/wukongim', '-config', configPath], {
        cwd: repo,
        env: { ...process.env, GOWORK: 'off' },
        stdio: ['ignore', 'pipe', 'pipe']
      });
    }

    proc.stdout?.on('data', (chunk: Buffer) => serverLogs.push(chunk.toString('utf8')));
    proc.stderr?.on('data', (chunk: Buffer) => serverLogs.push(chunk.toString('utf8')));

    try {
      await waitForReady(apiUrl, 60000);
    } catch (err) {
      throw new Error(`${String(err)}\nServer logs:\n${serverLogs.join('').slice(-2000)}`);
    }
  }, 65000);

  afterAll(async () => {
    if (proc) {
      proc.kill('SIGTERM');
      await new Promise((r) => setTimeout(r, 500));
      if (!proc.killed) {
        proc.kill('SIGKILL');
      }
    }
    if (dataDir) {
      rmSync(dataDir, { recursive: true, force: true });
    }
  });

  it('verifies auth rejection, Alice<->Bob person/group messaging, streaming CustomEvents, and /channel/messagesync recovery', async () => {
    await postJson(`${apiUrl}/user/token`, {
      uid: 'alice',
      token: 'alice-secret',
      device_flag: WuKongDeviceFlag.APP,
      device_level: 1
    });
    await postJson(`${apiUrl}/user/token`, {
      uid: 'bob',
      token: 'bob-secret',
      device_flag: WuKongDeviceFlag.APP,
      device_level: 1
    });
    await postJson(`${apiUrl}/channel`, {
      channel_id: 'harmony-room-1',
      channel_type: WuKongChannelType.GROUP,
      subscribers: ['alice', 'bob']
    });

    // 1. Bad token is rejected cleanly.
    const bad = WuKongEasySDK.createInstanceWithRuntime(createNodePlatformRuntime());
    bad.init(
      WuKongConfig.builder()
        .serverUrl(wsUrl)
        .uid('alice')
        .token('invalid-token')
        .maxReconnectAttempts(0)
        .build()
    );
    await expect(bad.connect()).rejects.toBeInstanceOf(WuKongAuthenticationError);
    bad.destroy();

    // 2. Connect Alice & Bob independently.
    const alice = WuKongEasySDK.createInstanceWithRuntime(createNodePlatformRuntime());
    const bob = WuKongEasySDK.createInstanceWithRuntime(createNodePlatformRuntime());
    alice.init(
      WuKongConfig.builder()
        .serverUrl(wsUrl)
        .uid('alice')
        .token('alice-secret')
        .pingInterval(1000)
        .pongTimeout(3000)
        .maxReconnectAttempts(0)
        .build()
    );
    bob.init(
      WuKongConfig.builder()
        .serverUrl(wsUrl)
        .uid('bob')
        .token('bob-secret')
        .pingInterval(1000)
        .pongTimeout(3000)
        .maxReconnectAttempts(0)
        .build()
    );

    try {
      const codec = new NodeCodecAdapter();
      const timeline = new StreamTimeline('harmony-room-1', codec, WuKongChannelType.GROUP);

      let resolveBobPerson!: (msg: Message) => void;
      const bobPersonP = new Promise<Message>((r) => {
        resolveBobPerson = r;
      });
      let resolveAlicePerson!: (msg: Message) => void;
      const alicePersonP = new Promise<Message>((r) => {
        resolveAlicePerson = r;
      });
      let resolveStreamFinish!: () => void;
      const streamFinishP = new Promise<void>((r) => {
        resolveStreamFinish = r;
      });

      bob.onMessage((msg: Message) => {
        if (msg.channelType === WuKongChannelType.PERSON && msg.fromUid === 'alice') {
          resolveBobPerson(msg);
        } else if (msg.channelId === 'harmony-room-1') {
          timeline.receive(msg);
        }
      });
      alice.onMessage((msg: Message) => {
        if (msg.channelType === WuKongChannelType.PERSON && msg.fromUid === 'bob') {
          resolveAlicePerson(msg);
        }
      });
      bob.onCustomEvent((evt: EventNotification) => {
        timeline.applyEvent(evt);
        if (evt.type === 'stream.finish') {
          resolveStreamFinish();
        }
      });

      await alice.connect();
      await bob.connect();
      expect(alice.isConnected()).toBe(true);
      expect(bob.isConnected()).toBe(true);

      // 3. Bidirectional person chat
      const ack1 = await alice.send('bob', WuKongChannelType.PERSON, MessagePayload.text('你好 Bob 🙂'));
      expect(ack1.reasonCode).toBe(WuKongReasonCode.SUCCESS);
      const bobGot = await bobPersonP;
      expect(bobGot.payloadAsRecord()?.['content']).toBe('你好 Bob 🙂');

      const ack2 = await bob.send('alice', WuKongChannelType.PERSON, MessagePayload.text('收到 Alice!'));
      expect(ack2.reasonCode).toBe(WuKongReasonCode.SUCCESS);
      const aliceGot = await alicePersonP;
      expect(aliceGot.payloadAsRecord()?.['content']).toBe('收到 Alice!');

      // 4. Durable stream parent + real HTTP /message/event + StreamTimeline projection
      const replyKey = 'harmony-reply-1';
      const baseAck = await alice.send(
        'harmony-room-1',
        WuKongChannelType.GROUP,
        MessagePayload.text(''),
        new SendOptions({
          clientMsgNo: replyKey,
          setting: new MessageSetting({ stream: true })
        })
      );
      expect(baseAck.reasonCode).toBe(WuKongReasonCode.SUCCESS);

      await postJson(`${apiUrl}/message/event`, {
        channel_id: 'harmony-room-1',
        channel_type: WuKongChannelType.GROUP,
        from_uid: 'alice',
        client_msg_no: replyKey,
        event_id: `${replyKey}:1`,
        event_type: 'stream.open',
        event_key: 'main',
        visibility: 'public',
        payload: { kind: 'text' }
      });
      await postJson(`${apiUrl}/message/event`, {
        channel_id: 'harmony-room-1',
        channel_type: WuKongChannelType.GROUP,
        from_uid: 'alice',
        client_msg_no: replyKey,
        event_id: `${replyKey}:2`,
        event_type: 'stream.delta',
        event_key: 'main',
        visibility: 'public',
        payload: { kind: 'text', delta: '你好🙂' }
      });
      await postJson(`${apiUrl}/message/event`, {
        channel_id: 'harmony-room-1',
        channel_type: WuKongChannelType.GROUP,
        from_uid: 'alice',
        client_msg_no: replyKey,
        event_id: `${replyKey}:3`,
        event_type: 'stream.delta',
        event_key: 'main',
        visibility: 'public',
        payload: { kind: 'text', delta: '鸿蒙EasySDK' }
      });
      await postJson(`${apiUrl}/message/event`, {
        channel_id: 'harmony-room-1',
        channel_type: WuKongChannelType.GROUP,
        from_uid: 'alice',
        client_msg_no: replyKey,
        event_id: `${replyKey}:4`,
        event_type: 'stream.finish',
        visibility: 'public',
        payload: { snapshot: { kind: 'text', text: '你好🙂鸿蒙EasySDK' } }
      });

      await streamFinishP;
      const rows = timeline.getRows();
      expect(rows.length).toBeGreaterThanOrEqual(1);
      expect(rows[rows.length - 1].text).toBe('你好🙂鸿蒙EasySDK');
      expect(rows[rows.length - 1].status).toBe('完成');

      // 5. Verify heartbeat runs cleanly for > 1.2s without disconnect
      await new Promise((r) => setTimeout(r, 1300));
      expect(alice.isConnected()).toBe(true);
      expect(bob.isConnected()).toBe(true);

      // 6. Verify /channel/messagesync (event_summary_mode: "full") snapshot recovery
      const history = await postJson(`${apiUrl}/channel/messagesync`, {
        login_uid: 'bob',
        channel_id: 'harmony-room-1',
        channel_type: WuKongChannelType.GROUP,
        start_message_seq: 0,
        end_message_seq: 0,
        limit: 40,
        pull_mode: 1,
        event_summary_mode: 'full'
      });
      const recovered = new StreamTimeline('harmony-room-1', codec, WuKongChannelType.GROUP);
      recovered.restore(history);
      const recoveredRow = recovered.getRows().find((r) => r.key === replyKey);
      expect(recoveredRow?.text).toBe('你好🙂鸿蒙EasySDK');
      expect(recoveredRow?.status).toBe('完成');
    } finally {
      alice.destroy();
      bob.destroy();
    }
  }, 30000);
});
