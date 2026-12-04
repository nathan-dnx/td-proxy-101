import { ethers } from "hardhat";
import * as dotenv from "dotenv";
import * as fs from "fs";
dotenv.config();

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));
const CACHE_FILE = ".deployed-proxy-sepolia.json";
const IMPL_SLOT = "0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc";

async function main() {
  const [signer] = await ethers.getSigners();
  const me = signer.address;

  const evalAddr = process.env.EVALUATOR_ADDRESS!;
  const tdAddr = process.env.TDERC20_ADDRESS!;
  const evaluator = await ethers.getContractAt("Evaluator", evalAddr);
  const td = await ethers.getContractAt("TDERC20_PROXY", tdAddr);

  async function waitMempoolClear() {
    for (let i = 0; i < 15; i++) {
      const [latest, pending] = await Promise.all([
        ethers.provider.getTransactionCount(me, "latest"),
        ethers.provider.getTransactionCount(me, "pending"),
      ]);
      if (pending <= latest) return;
      await sleep(3000);
    }
  }

  async function sendWithRetry<T>(label: string, fn: () => Promise<T>): Promise<T> {
    for (let attempt = 1; attempt <= 10; attempt++) {
      await waitMempoolClear();
      try {
        return await fn();
      } catch (err: any) {
        const msg = String(err?.message || err);
        if (msg.includes("in-flight") || msg.includes("nonce") || msg.includes("replacement")) {
          console.log(`[WAIT] ${label} — limite EIP-7702, retry ${attempt}/10 dans 6s...`);
          await sleep(6000);
          continue;
        }
        throw err;
      }
    }
    throw new Error(`Abandon apres 10 tentatives sur : ${label}`);
  }

  async function sendTx(label: string, fn: () => Promise<any>) {
    const tx = await sendWithRetry(label, fn);
    await tx.wait(1);
    await sleep(4000);
    console.log(`[OK]   ${label} (${tx.hash})`);
  }

  async function run(id: number, label: string, fn: () => Promise<any>) {
    if (await evaluator.exerciseProgression(me, id)) {
      console.log(`[SKIP] ${label}`);
      return;
    }
    await sendTx(label, fn);
  }

  async function getSlotImpl(proxyAddr: string): Promise<string> {
    const raw = await ethers.provider.getStorage(proxyAddr, IMPL_SLOT);
    return ethers.getAddress("0x" + raw.slice(-40));
  }

  // 1. Deploiement unique de la facade (qui deploie les 4 niveaux)
  let cache: Record<string, string> = fs.existsSync(CACHE_FILE)
    ? JSON.parse(fs.readFileSync(CACHE_FILE, "utf8"))
    : {};

  let solAddr = await evaluator.studentExerciseSolution(me);
  if (solAddr === ethers.ZeroAddress) {
    if (!cache.solAddr) {
      const factory = await ethers.getContractFactory("ExerciseSolution");
      const c = await sendWithRetry("deploy ExerciseSolution", () => factory.deploy());
      const tx = c.deploymentTransaction();
      if (tx) await tx.wait(1);
      await sleep(4000);
      cache.solAddr = await c.getAddress();
      fs.writeFileSync(CACHE_FILE, JSON.stringify(cache, null, 2));
      console.log(`[DEPLOY] ExerciseSolution -> ${cache.solAddr}`);
    }
    solAddr = cache.solAddr;
  } else {
    console.log(`[REUSE] ExerciseSolution -> ${solAddr}`);
  }

  const sol = await ethers.getContractAt("ExerciseSolution", solAddr);

  await run(0, "ex0 submitExercise", () => evaluator.submitExercise(solAddr));

  // Level 1: Minimal Proxy (EIP-1167)
  await run(1, "ex1 deployLogicMinimal", () => evaluator.ex1_deployLogicMinimal());
  await run(2, "ex2 deployMinimalProxyBytecode", () => evaluator.ex2_deployMinimalProxyBytecode());
  await run(3, "ex3 minimalProxyDelegates", () => evaluator.ex3_minimalProxyDelegates());

  // Level 2: Transparent Proxy (EIP-1967)
  const tpAddr = await sol.getTransparentProxy();
  const tpV2 = await sol.getTransparentLogicV2();
  const tpBroken = await sol.getTransparentLogicBroken();
  const tp = await ethers.getContractAt("TransparentProxy", tpAddr);

  await run(4, "ex4 transparentProxyBasics", () => evaluator.ex4_transparentProxyBasics());

  const done5 = await evaluator.exerciseProgression(me, 5);
  const done6 = await evaluator.exerciseProgression(me, 6);
  if (!done5 || !done6) {
    if ((await getSlotImpl(tpAddr)) !== ethers.getAddress(tpV2)) {
      await sendTx("upgrade TransparentProxy -> V2", () => tp.upgradeTo(tpV2));
    }
  }
  await run(5, "ex5 transparentUpgrade", () => evaluator.ex5_transparentUpgrade());
  await run(6, "ex6 transparentAdminGating", () => evaluator.ex6_transparentAdminGating());

  if (!(await evaluator.exerciseProgression(me, 7))) {
    if ((await getSlotImpl(tpAddr)) !== ethers.getAddress(tpBroken)) {
      await sendTx("upgrade TransparentProxy -> LogicBroken", () => tp.upgradeTo(tpBroken));
    }
  }
  await run(7, "ex7 transparentStorageCollision", () => evaluator.ex7_transparentStorageCollision());

  // Level 3: UUPS (EIP-1822)
  const uupsAddr = await sol.getUUPSProxy();
  const uupsV2 = await sol.getUUPSLogicV2();
  const uupsBad = await sol.getUUPSNonUpgradeable();
  const uups = await ethers.getContractAt("IUUPS", uupsAddr);

  await run(8, "ex8 uupsBasics", () => evaluator.ex8_uupsBasics());

  const done9 = await evaluator.exerciseProgression(me, 9);
  const done10 = await evaluator.exerciseProgression(me, 10);
  if (!done9 || !done10) {
    if ((await getSlotImpl(uupsAddr)) !== ethers.getAddress(uupsV2)) {
      await sendTx("upgrade UUPSProxy -> V2", () => uups.upgradeTo(uupsV2));
    }
  }
  await run(9, "ex9 uupsUpgrade", () => evaluator.ex9_uupsUpgrade());

  // Verification locale (sans gaz) que l'upgrade vers non-UUPS revert bien
  let brickReverted = false;
  try {
    await uups.upgradeTo.staticCall(uupsBad);
  } catch {
    brickReverted = true;
  }
  if (!brickReverted) throw new Error("UUPS brick protection failed!");
  console.log("[OK]   UUPS brick-protection verified (revert on non-UUPS)");
  await run(10, "ex10 uupsBrickProtection", () => evaluator.ex10_uupsBrickProtection());

  // Level 4: Beacon Proxy
  const beaconAddr = await sol.getBeacon();
  const beaconV2 = await sol.getBeaconLogicV2();
  const beacon = await ethers.getContractAt("UpgradeableBeacon", beaconAddr);

  await run(11, "ex11 beaconBasics", () => evaluator.ex11_beaconBasics());
  await run(12, "ex12 beaconStateIndependence", () => evaluator.ex12_beaconStateIndependence());

  if (!(await evaluator.exerciseProgression(me, 13))) {
    if ((await beacon.implementation()) !== ethers.getAddress(beaconV2)) {
      await sendTx("upgrade Beacon -> V2", () => beacon.upgradeTo(beaconV2));
    }
  }
  await run(13, "ex13 beaconUpgrade", () => evaluator.ex13_beaconUpgrade());

  const dec = await td.decimals();
  const pts = ethers.formatUnits(await td.balanceOf(me), dec);
  console.log(`\n=== SCORE FINAL TD-PROXY-101 : ${pts} / 38 ===`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});