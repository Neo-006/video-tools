import React from 'react';
import {Composition, staticFile} from 'remotion';
import type {Caption} from '@remotion/captions';
import {KineticCaptions} from './KineticCaptions';

export const RemotionRoot: React.FC = () => (
  <Composition
    id="KineticCaptions"
    component={KineticCaptions}
    width={1920}
    height={1080}
    fps={30}
    durationInFrames={210}
    defaultProps={{captionsFile: 'captions.json', captions: [] as Caption[]}}
    calculateMetadata={async ({props}) => {
      const captions: Caption[] = await fetch(staticFile(props.captionsFile)).then((r) => r.json());
      const lastMs = captions.length ? captions[captions.length - 1].endMs : 1000;
      return {props: {...props, captions}, durationInFrames: Math.ceil(((lastMs + 500) / 1000) * 30)};
    }}
  />
);
