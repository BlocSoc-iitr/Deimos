// What the phone app sends for one proof (toUpload in its lib/models/benchmark_item.dart).
// Everything measured grows with `seconds`, so the mean of results of 1, 2 and 6 seconds is result(3).
export const result = (seconds = 1, changes = {}, phone = {}) => ({
  circuit: 'sha256',
  framework: 'MoPro',
  language: 'circom',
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
