import React from 'react';
import {AbsoluteFill, Sequence, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {createTikTokStyleCaptions, type Caption, type TikTokPage} from '@remotion/captions';

const PAGE_MS = 1200; // how long words are grouped on screen together

const Page: React.FC<{page: TikTokPage}> = ({page}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const nowMs = page.startMs + (frame / fps) * 1000;
  const pop = spring({frame, fps, config: {damping: 12, stiffness: 200}});
  return (
    <AbsoluteFill style={{justifyContent: 'flex-end', alignItems: 'center', paddingBottom: 140}}>
      <div style={{fontFamily: 'DejaVu Sans, sans-serif', fontSize: 92, fontWeight: 900, textTransform: 'uppercase',
        transform: `scale(${0.85 + 0.15 * pop})`, display: 'flex', flexWrap: 'wrap', justifyContent: 'center', columnGap: '0.5em', maxWidth: 1700,
        WebkitTextStroke: '10px black', paintOrder: 'stroke'}}>
        {page.tokens.map((t) => {
          const active = t.fromMs <= nowMs && nowMs < t.toMs;
          return (
            <span key={t.fromMs} style={{color: active ? '#FFCC00' : 'white',
              display: 'inline-block', transform: active ? 'translateY(-6px) scale(1.06)' : 'none'}}>
              {t.text.trim()}
            </span>
          );
        })}
      </div>
    </AbsoluteFill>
  );
};

export const KineticCaptions: React.FC<{captions: Caption[]; captionsFile: string}> = ({captions}) => {
  const {fps} = useVideoConfig();
  const {pages} = createTikTokStyleCaptions({captions, combineTokensWithinMilliseconds: PAGE_MS});
  return (
    <AbsoluteFill>
      {pages.map((page, i) => {
        const next = pages[i + 1]?.startMs ?? page.startMs + page.durationMs;
        const from = Math.round((page.startMs / 1000) * fps);
        const dur = Math.max(1, Math.round(((next - page.startMs) / 1000) * fps));
        return (
          <Sequence key={i} from={from} durationInFrames={dur}>
            <Page page={page} />
          </Sequence>
        );
      })}
    </AbsoluteFill>
  );
};
