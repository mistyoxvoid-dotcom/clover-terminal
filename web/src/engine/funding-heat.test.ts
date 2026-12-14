/// <reference lib="deno.ns" />
/* MODIFIED by Clover Terminal: new file; tests for the robust heat clamp (Item 2). */
import { assertEquals } from 'jsr:@std/assert@1';
import { robustClamp, shadeOf, summarize } from './funding-heat.ts';

Deno.test('the robust clamp ignores one spike', () => {
  const values = [-1, 248.17, ...Array.from({ length: 98 }, (_, i) => (i - 49) / 10)];
  const clamp = robustClamp(values);
  assertEquals(clamp > 0 && clamp < 6, true, `clamp is ${clamp}`);
  assertEquals(shadeOf(248.17, clamp), 255, 'the spike saturates');
});

Deno.test('few values fall back to the largest', () => {
  assertEquals(robustClamp([1, -5, 2]), 5);
  assertEquals(robustClamp([]), 0);
});

Deno.test('summarize reports the clamp', () => {
  const points = Array.from({ length: 100 }, (_, i) => ({ time: i, value: (i - 50) / 10, change: (i - 50) / 10 }));
  points.push({ time: 100, value: 248.17, change: 248.17 });
  const s = summarize('oi', points);
  assertEquals(s.maxAbs, 248.17);
  assertEquals(s.clampAbs > 0 && s.clampAbs < s.maxAbs, true, `clamp is ${s.clampAbs}`);
});
