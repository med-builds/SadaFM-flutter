#!/usr/bin/env node
/**
 * Exports SadaFM's localized (en/fr/ar) quiz packs and game packs from
 * `SadaFM-frontend` into shared JSON assets for Flutter (`assets/engagement/`).
 *
 * Usage (requires Node 22.6+ with TypeScript type stripping, or `npx tsx`):
 *   node --experimental-strip-types scripts/export-engagement-packs.mjs ../SadaFM-frontend
 */
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const frontendRoot = path.resolve(process.argv[2] ?? '../SadaFM-frontend');
const dataAccessDir = path.join(
  frontendRoot,
  'src/app/features/room/data-access',
);
const outDir = path.resolve('assets/engagement');

async function main() {
  if (!fs.existsSync(dataAccessDir)) {
    console.error(`SadaFM-frontend data-access dir not found: ${dataAccessDir}`);
    process.exit(1);
  }

  fs.mkdirSync(outDir, { recursive: true });

  const quizMod = await import(
    pathToFileURL(path.join(dataAccessDir, 'quiz-packs/index.ts')).href
  );
  const gameMod = await import(
    pathToFileURL(path.join(dataAccessDir, 'game-packs/index.ts')).href
  );

  const quizPayload = {
    schemaVersion: 1,
    packs: quizMod.PREBUILT_QUIZ_PACKS,
  };

  const gamePayload = {
    schemaVersion: 1,
    hotSeat: gameMod.HOT_SEAT_PACKS,
    wordClue: gameMod.WORD_CLUE_PACKS,
    storyChain: gameMod.STORY_CHAIN_PACKS,
    twoTruths: gameMod.TWO_TRUTHS_PACKS,
    twoTruthsIcebreakers: gameMod.TWO_TRUTHS_ICEBREAKERS,
    polls: gameMod.POLL_PACKS,
  };

  fs.writeFileSync(
    path.join(outDir, 'quiz_packs.json'),
    `${JSON.stringify(quizPayload, null, 2)}\n`,
  );
  fs.writeFileSync(
    path.join(outDir, 'game_packs.json'),
    `${JSON.stringify(gamePayload, null, 2)}\n`,
  );

  console.log(
    `Exported ${quizPayload.packs.length} quiz packs and 5 game pack groups to ${outDir}`,
  );
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
