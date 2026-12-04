# Proxy and Upgradability 101 — Solution (38 / 38 on Sepolia)

Implémentation complète des 4 patterns de proxies EVM from scratch (sans héritage de librairies externes) sur Sepolia : Minimal Proxy EIP-1167 (45 bytes), Transparent Proxy EIP-1967 (admin gating & démonstration de collision de storage), UUPS EIP-1822 (`proxiableUUID` & protection anti-brick) et Beacon Proxy multi-instances.

## Résumé du rendu
* **Adresse étudiant (Sepolia) :** `0x08ED670e7BDF900bB1dA81f039AEA2708ea2E9b1`
* **Score `TD-PROXY-101` :** **38 / 38**
* **Evaluator :** `0x4a78Ed38B27fe5287eaB77aB40252a1635909AE8`
* **Points Token (`TD-PROXY-101`) :** `0xf0Ad8a1001814Ead7fc85dC5Af764EE0580a2da2`
* **Facade `ExerciseSolution` :** `0xFdB6aB23DC8e29B58B6c28B14c65a37B8B117FF0`

## Architecture implémentée (`contracts/ExerciseSolution.sol`)

| Niveau | Contrats | Détails techniques |
| :--- | :--- | :--- |
| **Level 1 — Minimal Proxy (EIP-1167)** | `LogicV1` + clone raw bytecode (`create`) | Déploiement du bytecode canonique exact de 45 bytes (`363d3d373d3d3d363d73<impl>5af43d82803e903d91602b57fd5bf3`) |
| **Level 2 — Transparent Proxy (EIP-1967)** | `TransparentProxy`, `LogicV1`, `LogicV2`, `LogicBroken` | Slots EIP-1967 (`IMPL_SLOT`, `ADMIN_SLOT`), dispatch transparent (`ifAdmin`), flag d'initialisation hors slot 1 pour préserver le comportement de `LogicBroken` |
| **Level 3 — UUPS (EIP-1822)** | `UUPSProxy`, `UUPSLogicV1`, `UUPSLogicV2`, `UUPSNonUpgradeable` | `upgradeTo` admin-gated dans l'implémentation avec vérification `proxiableUUID() == IMPL_SLOT` (revert sur impl non-UUPS) |
| **Level 4 — Beacon Proxy** | `UpgradeableBeacon`, `BeaconProxy` (A & B), `LogicV1`, `LogicV2` | Slot EIP-1967 `BEACON_SLOT`, lecture dynamique de `implementation()` à chaque appel et mise à jour atomique des deux proxies |

## Exercices validés on-chain

| Exercice | Points | Transaction Sepolia |
| :--- | :---: | :--- |
| `ex0` — `submitExercise` | 2 | `0x76c17fc42c949ee65eac4cb0d4665092cf3675365b6adbc1f8e2385e1003fb8d` |
| `ex1` — `ex1_deployLogicMinimal` | 2 | `0x17b7142b92dd73d6bb6593555684a200383a4b064e693c776852fa1bf8c84384` |
| `ex2` — `ex2_deployMinimalProxyBytecode` | 3 | `0x6a76ae19d29afad7343121bfe8a3b0f03415157187eefab9e3415c2a08ebd828` |
| `ex3` — `ex3_minimalProxyDelegates` | 2 | `0x618ae94c1021f39e8f6cadb74feff6e574ef41d795e724d3fcaee8902b8c91f0` |
| `ex4` — `ex4_transparentProxyBasics` | 3 | `0xb38aa1ee02d7e4dfdff8a5728ea651a1190eab2a2a3fe27c034ef4044a9e5cd2` |
| Upgrade Transparent -> `LogicV2` | — | `0xe4df1dd643c58fa779a3de3b54e13e973b1ab04f28b7cfdc5d470364e508ae34` |
| `ex5` — `ex5_transparentUpgrade` | 3 | `0x8466e298b7873d3b99df5dae341cf428d8413d7b1e7712f6f9e3204c4f7e6ec4` |
| `ex6` — `ex6_transparentAdminGating` | 3 | `0x323496ed2a215022764e4190c24e9139036a1de1cf36b8d4859811a2887baf10` |
| Upgrade Transparent -> `LogicBroken` | — | `0x97d39f0ac99c700f06eeeb4d9a38d485c33c05e867c81037c7642228be4617ec` |
| `ex7` — `ex7_transparentStorageCollision` | 3 | `0x3abd9fdc2008094479194f0031786abc08baa9c0de1845eced7732accec5b60e` |
| `ex8` — `ex8_uupsBasics` | 3 | `0x6ede7b185f53582af30ec5c20b240d4ce4af552e0df892f7d499eff06869270a` |
| Upgrade UUPS -> `UUPSLogicV2` | — | `0x5b417dedd50c5ec677d0e2106680e4dbf221b37abe106cd558634aa1d647974f` |
| `ex9` — `ex9_uupsUpgrade` | 3 | `0x3e3afa697f62691061ebb1c9345cae9ed567776e45fe5c30dcb4e5e384725efd` |
| `ex10` — `ex10_uupsBrickProtection` | 4 | `0x82110d40eb19f9bf0f9be520e9fec8863639772da59ae62326b8cd2f73026c90` |
| `ex11` — `ex11_beaconBasics` | 2 | `0x1088a6b3146772a707d5c2c6d4d7dafb072c190192979472ac7b7a223d86b68a` |
| `ex12` — `ex12_beaconStateIndependence` | 2 | `0xbfe61bd8fa5e0f3b464b01c1657f237bca94ac51a70a52a68091b549b4310e0d` |
| Upgrade Beacon -> `LogicV2` | — | `0xa958e9bff4e10d9397fd01017a1168c9f9b664b6ea1d49296389d64fd4880f54` |
| `ex13` — `ex13_beaconUpgrade` | 3 | `0xcc2e2ddd16463651891f804cb8791a548b13a6da84d9b878a9c3eb10fcdf6ca6` |

## Reproduire
```bash
npm install
cp .env.example .env # renseigner PRIVATE_KEY, SEPOLIA_RPC_URL et les adresses Sepolia
npx hardhat compile
npx hardhat run scripts/solve-sepolia.ts --network sepolia
```
