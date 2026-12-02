// T1: 목록 API를 단계별로 부른다. 앞 응답이 늦어도 정해진 속도로 보낸다(constant-arrival-rate).
import http from 'k6/http';

const steps = (__ENV.STEPS || '50,100,150,200,250,300').split(',').map(Number);
const len = Number(__ENV.STEP_SECONDS || 60);
const gap = 15; // 앞 단계가 다 끝난 뒤 시작한다
const scenarios = {
  warm: { executor: 'constant-arrival-rate', rate: 20, duration: '20s', preAllocatedVUs: 20, maxVUs: 50, gracefulStop: '10s' },
};
steps.forEach((r, i) => {
  scenarios[`rps_${r}`] = {
    executor: 'constant-arrival-rate', rate: r, duration: `${len}s`, startTime: `${35 + i * (len + gap)}s`,
    preAllocatedVUs: Math.min(150, r), maxVUs: 300, gracefulStop: '10s',
  };
});

export const options = {
  scenarios,
  insecureSkipTLSVerify: true, // 자체 서명 인증서
  discardResponseBodies: true,
  systemTags: ['scenario', 'status', 'error_code'],
  // 중단 조건: 절반 넘게 실패
  thresholds: { http_req_failed: [{ threshold: 'rate<0.5', abortOnFail: true, delayAbortEval: '40s' }] },
};

const params = { headers: { 'X-Api-Key': __ENV.KEY }, timeout: '10s' };
export default function () {
  http.get(`${__ENV.BASE}/api/files`, params);
}
export function handleSummary(data) {
  return { '/out/k6-summary.json': JSON.stringify(data, null, 1) };
}
