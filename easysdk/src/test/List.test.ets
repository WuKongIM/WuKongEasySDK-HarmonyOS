import clientLifecycleTest from './ClientLifecycle.test';
import loggingSecurityTest from './LoggingSecurity.test';
import protocolTest from './Protocol.test';
import streamingTest from './Streaming.test';

export default function testsuite() {
  protocolTest();
  clientLifecycleTest();
  streamingTest();
  loggingSecurityTest();
}
