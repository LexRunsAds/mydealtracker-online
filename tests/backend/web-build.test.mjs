import test from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, mkdir, readFile, readdir, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { buildWeb, PUBLIC_FILES } from "../../scripts/build-web.mjs";

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), "ezdealtrack-web-test-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  for (const name of PUBLIC_FILES) await writeFile(join(root, name), `Synthetic public fixture: ${name}`);
  return root;
}

test("website bundle includes exactly the public assets and preserves Functions at the repository root", async t => {
  const sourceDir = await fixture(t);
  for (const file of ["ios/private.swift", "tests/example.test.mjs", ".github/workflows/ci.yml", "functions/api/deals.js"]) {
    const parts = file.split("/");
    await mkdir(join(sourceDir, ...parts.slice(0, -1)), { recursive: true });
    await writeFile(join(sourceDir, file), "Synthetic development fixture");
  }
  for (const file of ["schema.sql", "README.md", "archive.zip", "unexpected.html"])
    await writeFile(join(sourceDir, file), "Must not be a public asset");
  await mkdir(join(sourceDir, "web-dist"));
  await writeFile(join(sourceDir, "web-dist/stale-file.txt"), "Old artifact");

  const { outputDir, fileCount } = await buildWeb({ sourceDir });
  assert.equal(fileCount, PUBLIC_FILES.length);
  assert.deepEqual((await readdir(outputDir)).sort(), [...PUBLIC_FILES].sort());
  for (const name of PUBLIC_FILES) {
    assert.equal(await readFile(join(outputDir, name), "utf8"), `Synthetic public fixture: ${name}`);
  }
  assert.equal(await readFile(join(sourceDir, "functions/api/deals.js"), "utf8"), "Synthetic development fixture");
});

test("a missing required public asset fails before replacing the previous output", async t => {
  const sourceDir = await fixture(t);
  await mkdir(join(sourceDir, "web-dist"));
  await writeFile(join(sourceDir, "web-dist/previous.txt"), "Previous build");
  await rm(join(sourceDir, "index.html"));
  await assert.rejects(buildWeb({ sourceDir }), { code: "ENOENT" });
  assert.equal(await readFile(join(sourceDir, "web-dist/previous.txt"), "utf8"), "Previous build");
});

test("main builds without the future support page, then includes it once added", async t => {
  const sourceDir = await fixture(t);
  await rm(join(sourceDir, "support.html"));
  const first = await buildWeb({ sourceDir });
  assert.equal(first.fileCount, PUBLIC_FILES.length - 1);
  assert.deepEqual((await readdir(first.outputDir)).sort(), PUBLIC_FILES.filter(name => name !== "support.html").sort());
  await writeFile(join(sourceDir, "support.html"), "Public support");
  const second = await buildWeb({ sourceDir });
  assert.equal(second.fileCount, PUBLIC_FILES.length);
  assert.equal(await readFile(join(second.outputDir, "support.html"), "utf8"), "Public support");
});

test("an invalid optional support asset still fails before replacing output", async t => {
  const sourceDir = await fixture(t);
  await rm(join(sourceDir, "support.html"));
  await mkdir(join(sourceDir, "support.html"));
  await mkdir(join(sourceDir, "web-dist"));
  await writeFile(join(sourceDir, "web-dist/previous.txt"), "Previous build");
  await assert.rejects(buildWeb({ sourceDir }), /Expected a regular public asset: support.html/);
  assert.equal(await readFile(join(sourceDir, "web-dist/previous.txt"), "utf8"), "Previous build");
});
