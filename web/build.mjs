import { build } from "esbuild";
import { fileURLToPath } from "node:url";

const banner = `/*! Foldmark page script. This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0: http://mozilla.org/MPL/2.0/ */
/*! Includes @mozilla/readability, Copyright (c) 2010 Arc90 Inc and Mozilla, Apache License 2.0: http://www.apache.org/licenses/LICENSE-2.0 */`;

await build({
  entryPoints: [fileURLToPath(new URL("src/index.js", import.meta.url))],
  outfile: fileURLToPath(new URL("../App/Resources/foldmark.js", import.meta.url)),
  bundle: true,
  minify: true,
  format: "iife",
  target: "safari26",
  legalComments: "inline",
  banner: { js: banner },
});
