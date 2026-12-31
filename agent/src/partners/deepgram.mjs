// Speech in and out. The recording is held in memory only while it is being transcribed.
import { json } from './gateway.mjs';
import { newId } from '../store.mjs';

const KEEP = 10 * 60_000;

export function createVoice(gateway) {
  const clips = new Map();   // spoken replies, in memory, gone after ten minutes
  const sweep = () => { for (const [id, c] of clips) if (Date.now() - c.made > KEEP) clips.delete(id); };
  return {
    async hear(audio, type) {
      const res = await gateway.call('deepgram', '/v1/listen?model=nova-3&smart_format=true&mip_opt_out=true',
        { method: 'POST', headers: { 'content-type': type }, body: audio }, 20_000);
      return (await res.json()).results?.channels?.[0]?.alternatives?.[0]?.transcript?.trim() ?? '';
    },
    /** Returns a clip id, or null when there is no voice; the reply still arrives as text. */
    async say(text, session) {
      await gateway.refresh();
      if (!gateway.base('deepgram')) return null;
      try {
        const res = await gateway.call('deepgram', '/v1/speak?model=aura-2-cordelia-en&encoding=mp3&mip_opt_out=true', json({ text }), 8000);
        sweep();
        const id = newId();
        clips.set(id, { audio: Buffer.from(await res.arrayBuffer()), made: Date.now(), session });
        return id;
      } catch { return null; }
    },
    clip: id => { sweep(); return clips.get(id)?.audio; },
    forget: session => { for (const [id, c] of clips) if (c.session === session) clips.delete(id); },
    status: () => gateway.base('deepgram') && gateway.proven('deepgram') ? 'live' : 'off',
  };
}
