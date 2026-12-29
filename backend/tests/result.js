import { readFileSync } from 'node:fs';

const app = new URL('../../benchmarking-suite/moPro/mopro-example-app/flutter/lib/models/benchmark_item.dart', import.meta.url);
export const benchmarkVersion = Number(readFileSync(app, 'utf8').match(/benchmarkVersion = (\d+);/)[1]);

// What the phone app sends for one proof: toUpload in its lib/models/benchmark_item.dart.
export const result = (seconds, changes = {}, phone = {}) => ({
  circuit: 'sha256',
  framework: 'MoPro',
  language: 'circom',
  benchmarkVersion,
  inputSize: 64,
  provingTimeMiliSeconds: seconds * 1000,
  verificationTimeMiliSeconds: seconds * 100,
  proofSize: seconds * 1024,
  preprocessingSize: seconds * 4 * 1024 ** 2,
  temperatureC: seconds * 2.5,
  customInputs: { 'Input 64': '[1, 2, 3]' },
  timestamp: '2026-12-01T10:00:00.000Z',
  deviceInfo: {
    platform: 'Android',
    device: 'Pixel 8',
    manufacturer: 'Google',
    deviceId: 'pixel-1',
    systemVersion: '15',
    memory: {
      totalPhysicalMemory: 8 * 1024 ** 3,
      peakMemoryUsage: seconds * 256 * 1024 ** 2,
      peakMemoryLoadInPercentage: seconds * 5,
    },
    cpu: { cpuTimeMs: seconds * 4000, cpuPercent: seconds * 40 },
    ...phone,
  },
  ...changes,
});

export const iPhone = { platform: 'iOS', device: 'iPhone 15 Pro', deviceId: 'iphone-1' };
