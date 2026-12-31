// What a permanently deleted session keeps outside its log: the lifecycle journal's call records and
// tool results (OH and iOS engines) and tool output spilled to temp files. Generated media and the
// index records that name the session are the person's output files: an ordinary deletion keeps
// them, only one that asks (`media`, an incognito conversation) removes them. Attachments are content-addressed and shared between
// sessions (`attachments/v1`): nothing says which session owns one, so they are not touched here.
import { createHash } from "node:crypto";
import { readdir, readFile, rm } from "node:fs/promises";
import { homedir, tmpdir } from "node:os";
import { join, sep } from "node:path";

const names = (path) => readdir(path).catch((error) => { if (error.code === "ENOENT") return []; throw error; });

export async function forgetSessionResidue(ctx, sessionId, { media = false, tmp = tmpdir(), dshHome } = {}) {
  await ctx.get("ohosLifecycle")?.forgetSession(sessionId);
  // dsh-spill-local keeps `<tmp>/dsh-spill-<6>/session-<sha256(id), 12 hex>/`, one root per engine start.
  const spill = `session-${createHash("sha256").update(sessionId).digest("hex").slice(0, 12)}`;
  for (const root of await names(tmp)) {
    if (/^dsh-spill-[A-Za-z0-9]{6}$/.test(root)) await rm(join(tmp, root, spill), { recursive: true, force: true });
  }
  if (!media) return;
  // dsh-media: `works/<date>/<rid>.json` names the session and the files it published under `<cwd>/generated/`.
  const works = join(dshHome ?? (process.env.DSH_HOME?.trim() || join(homedir(), ".dsh")), "media", "dsh-media", "works");
  for (const date of await names(works)) {
    for (const name of await names(join(works, date))) {
      if (!name.endsWith(".json")) continue;
      const index = join(works, date, name);
      const text = await readFile(index, "utf8");
      let record;
      try { record = JSON.parse(text); } catch { continue; }
      if (record?.sessionId !== sessionId) continue;
      const generated = typeof record.cwd === "string" ? join(record.cwd, "generated") + sep : undefined;
      for (const item of Array.isArray(record.media?.items) ? record.media.items : []) {
        // Only what the record itself placed under its own output folder.
        if (generated && typeof item?.path === "string" && join(item.path) === item.path && item.path.startsWith(generated))
          await rm(item.path, { force: true }).catch(({ code }) => {
            // The caller logs the message, and fs puts the file's name in it.
            throw Object.assign(new Error(`generated media not removed: ${code}`), { code });
          });
      }
      await rm(index, { force: true });
    }
  }
}
