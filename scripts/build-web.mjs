import { copyFile, lstat, mkdir, rm } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repositoryRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");

// Only intentionally public website files belong in the deployed asset bundle.
// Add a new asset here when adding it to the website; do not copy the whole repo.
export const PUBLIC_FILES = Object.freeze([
  "index.html",
  "admin.html",
  "privacy.html",
  "support.html",
  "terms.html",
  "_headers",
  "ezdealtrack-landing-v4.css",
  "ezdealtrack-modern-v3.css",
  "apple-touch-icon.png",
  "favicon-192x192.png",
  "favicon-32x32.png",
  "favicon.ico",
  "og-share-image.png"
]);

export async function buildWeb({ sourceDir = repositoryRoot } = {}) {
  const root = resolve(sourceDir);
  const outputDir = join(root, "web-dist");

  // support.html arrives with the app release; bootstrap must also build main.
  // No other missing asset is optional. Validate before replacing prior output.
  const publicFiles = [];
  for (const name of PUBLIC_FILES) {
    let source;
    try {
      source = await lstat(join(root, name));
    } catch (error) {
      if (name === "support.html" && error.code === "ENOENT") continue;
      throw error;
    }
    if (!source.isFile() || source.isSymbolicLink()) {
      throw new Error(`Expected a regular public asset: ${name}`);
    }
    publicFiles.push(name);
  }

  await rm(outputDir, { recursive: true, force: true });
  await mkdir(outputDir, { recursive: true });
  for (const name of publicFiles) {
    await copyFile(join(root, name), join(outputDir, name));
  }
  return { outputDir, fileCount: publicFiles.length };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  buildWeb().then(({ fileCount }) => {
    console.log(`Prepared ${fileCount} public website assets in web-dist/.`);
  }).catch(error => {
    console.error(`Website build failed: ${error.message}`);
    process.exitCode = 1;
  });
}
