// "Your copy": one file in the person's own Box, only after they said yes in the app.
export function createKeepsakes(gateway) {
  return {
    async save(name, markdown) {
      await gateway.refresh();
      if (!gateway.base('box')) return null;
      const form = new FormData();   // Box needs the attributes part before the file part
      form.append('attributes', JSON.stringify({ name, parent: { id: '0' } }));
      form.append('file', new Blob([markdown], { type: 'text/markdown' }), name);
      try {
        const res = await gateway.call('box', '/upload/files/content', { method: 'POST', body: form }, 20_000);
        const file = (await res.json()).entries?.[0];
        return file ? { id: file.id, url: `https://app.box.com/file/${file.id}` } : null;
      } catch { return null; }
    },
    status: () => gateway.base('box') && gateway.proven('box') ? 'live' : 'local',
  };
}
