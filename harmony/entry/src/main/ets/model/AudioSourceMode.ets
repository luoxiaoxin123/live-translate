export enum AudioSourceMode {
  MEDIA = 'MEDIA',
  MIC = 'MIC',
  MEDIA_AND_MIC = 'MEDIA_AND_MIC'
}

export function audioSourceNeedsPlaybackCapture(mode: AudioSourceMode): boolean {
  return mode === AudioSourceMode.MEDIA || mode === AudioSourceMode.MEDIA_AND_MIC;
}

export function audioSourceNeedsMicrophone(mode: AudioSourceMode): boolean {
  return mode === AudioSourceMode.MIC || mode === AudioSourceMode.MEDIA_AND_MIC;
}

export function audioSourceFromStorage(raw: string): AudioSourceMode {
  if (raw === AudioSourceMode.MIC) {
    return AudioSourceMode.MIC;
  }
  if (raw === AudioSourceMode.MEDIA_AND_MIC) {
    return AudioSourceMode.MEDIA_AND_MIC;
  }
  return AudioSourceMode.MEDIA;
}
