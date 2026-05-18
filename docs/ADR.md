# ADR-0001: Per-Protocol Custom Deposit + Withdrawal Modules for an Auto-Rebalancer Safe

**Status**: Accepted
**Date**: 2026-05-12
**Deciders**: P2P engineering (Auto-Rebalancer track)
**Scope**: The Safe-module authorisation layer for the P2P.org Auto-Rebalancer
  product when the end user's wallet is a Gnosis Safe (non-MPC). Deposits *and*
  withdrawals across a fixed allow-listed set of yield protocols are within
  scope. Manual user-initiated transfers, owner management, threshold/guard
  changes, and arbitrary on-behalf-of approvals are explicitly out of scope.

---

## Context

The Auto-Rebalancer is a non-custodial DeFi yield-routing service. For end
users on MPC custody (Fireblocks, Fordefi, BitGo, Copper) the bot's
authorisation lives in the custodian's policy engine — see the Protection
Layer prototype's "Connect Wallet" flow (`p2p_protection_layer_all_screens.html`).
For end users on a Safe smart account, the equivalent authorisation surface
must be expressed on-chain.

The two industry-standard mechanisms on Safe v1.5+ are:

1. **Zodiac Roles Modifier v2** — one module, one centralised permissions
   policy data structure, module rewrites the threshold to 1 for whitelisted
   call shapes.
2. **Per-protocol custom Safe modules** — many tiny modules, each enabled on
   the Safe, each hardcoded to one protocol/asset/recipient.

The closely-related repo
[`defi-withdrawal-safe-modules`](../../defi-withdrawal-safe-modules/) has
already adopted the **per-protocol custom-module** pattern for the
P2P + Edge joint Mellow curator Safe, but constrained to withdrawal-only.
Its [ADR-0001](../../defi-withdrawal-safe-modules/docs/ADR.md) explains the
reasoning at length: the policy DSL on Mellow's nested `Subvault.call` is the
deciding factor and custom modules trade onboarding speed for audit clarity
and misconfiguration resistance.

This repo answers the second-order question:

> *Does the same custom-module pattern transfer to an end-user Safe holding
> funds directly (no Mellow Subvault layer), supporting **deposits and
> withdrawals** for an off-chain Auto-Rebalancer bot?*

---

## Decision

> **Use per-protocol custom Safe v1.5 modules as the on-chain authorisation
> layer for the Auto-Rebalancer when the end user's wallet is a Safe.
> Deploy one module per `(protocol-family, direction)` tuple bound at
> construction to `(Safe, target, asset, rebalancerBot)`. Each module has one
> external entry function (`deposit` / `withdraw` / `withdrawAll` /
> `requestRedeem` / `cooldown` / `unstake`), no admin, no upgrade path, and
> hardcoded recipient pinning in every protocol call.**

Concretely, the module catalogue ships:

```
src/
├── base/                                       — shared abstract layer
│   ├── BaseRebalancerModule.sol                — auth + execTransactionFromModule helper
│   ├── BaseDepositModule.sol                   — approve→supply→re-zero pattern
│   ├── BaseWithdrawalModule.sol                — single-call redeem/withdraw
│   ├── Erc4626DepositModule.sol                — concrete 4626 deposit
│   └── Erc4626WithdrawalModule.sol             — concrete 4626 redeem
├── aave-v3/                                    — Pool.supply / Pool.withdraw
├── sparklend/                                  — Aave V3 ABI fork
├── compound-v3/                                — Comet.supplyTo / Comet.withdrawTo
├── sky/                                        — sUSDS, sDAI (4626)
├── spark/                                      — Spark Savings sUSDC (4626)
├── fluid/                                      — fUSDC, fUSDT (4626)
├── morpho/                                     — MetaMorpho vaults (4626)
├── maple/                                      — deposit (4626) + request + redeem
├── lido/                                       — stETH submit + WithdrawalQueue request
└── ethena/                                     — sUSDe deposit + cooldown + unstake
```

### Authorisation model

A call to the module's entry function is permitted when:

- `msg.sender == rebalancerBot` (the off-chain executor, immutable per module), OR
- `IOwnerManager(safe).isOwner(msg.sender)` (manual fallback by a Safe owner).

The owner-allowlist is read live from the Safe so owner rotations propagate
without redeploys. The `rebalancerBot` is immutable; to rotate it, the user
deploys new modules and `disableModule`s the old ones — same 1-of-N-owner
ergonomics as adding/removing a protocol.

### Hardcoded invariants every module preserves

| Property | Value |
|---|---|
| operation | `Call` (no DelegateCall) |
| value | `0` for ERC-20 paths; explicit ETH value for Lido stake |
| target | The immutable protocol contract (`target`) or the immutable asset ERC-20 |
| recipient (`onBehalfOf` / `to` / `dst` / `receiver` / `owner`) | pinned to the bound Safe in calldata |
| asset | immutable per module — cannot be swapped at call time |
| amount measurement | `asset.balanceOf(safe)` delta — ground truth across protocols that omit return data (Comet) or use rounding-sensitive math (Aave, ERC-4626) |
| allowance hygiene | reset to 0 → set to amount → call → reset to 0 (USDT-safe) |
| Safe management | unreachable (no module path to owners / threshold / modules / guards / fallback handler) |

### Per-protocol named subclasses

For audit and runbook clarity, ERC-4626 protocols (Sky, Spark, Fluid, Morpho,
Maple deposit, Ethena deposit) each ship a thin named wrapper (e.g.
`MorphoVaultDepositModule extends Erc4626DepositModule`) instead of users
configuring `Erc4626DepositModule` instances directly. This keeps the
deployment manifest readable and the runbook unambiguous about which protocol
is bound. The wrapper adds zero logic — same audit story as the existing
`defi-withdrawal-safe-modules` pattern.

---

## Why not Zodiac Roles Modifier (default)?

The Roles answer would express the deposit and withdrawal allow-list as a
single policy with rows like
`(target, selector, paramConditions)` per protocol per direction. For the
shape this product needs — fewer than a dozen protocols, fixed selectors,
recipient parameter pinned to `safe`, no per-amount caps — the policy is
small, but the misconfiguration surface remains structural:

1. **Compiler-generated calldata vs DSL byte offsets.** Modules express
   `onBehalfOf = safe` as Solidity. A Roles policy expresses the same
   constraint as a byte-offset condition on the supply selector's parameters.
   Real audit findings exist where a Roles offset was miscalculated by 32
   bytes and an "explicit constraint" was effectively unconstrained. The
   modules eliminate this class of bug by construction.

2. **Approve-then-supply atomicity.** A deposit must approve and then
   supply in a defined order with allowance hygiene around it. Expressing
   that as a Roles policy means a multi-row whitelist where each row is
   correct in isolation but the *sequence* is not enforced — the bot could
   call `approve(target, MAX)` then never call `supply`, leaving a hot
   allowance. The deposit module bundles the three calls into a single
   atomic external function, removing the "leftover allowance" attack
   surface.

3. **Maple's two-phase withdrawal + Ethena's cooldown + Lido's queue.**
   These each have multi-step protocol-side semantics that the module
   compiles into discrete, single-purpose entry functions
   (`requestRedeem`, `redeem`, `cooldown`, `unstake`, `requestWithdrawal`).
   A Roles policy reduces each step to a permissioned call but provides no
   structural narration that ties them together — the modules carry that
   narration in their names and event schema.

Roles remains a defensible choice for the long tail of low-stakes
high-churn integrations and as a coverage bridge while a custom module is
under audit. When both are present, the custom module replaces the Roles
permission for that venue; duplicate authority is not allowed.

---

## What this does NOT mean

- **The end user's owner key keeps full power.** The modules add a scoped
  delegate path; they do not remove the owner-signed path. The user can
  `disableModule` any module at any time with a single-owner-signed Safe tx.
- **The `rebalancerBot` is not a Safe owner.** It is a separate key bound
  by immutable into each module. Adding/rotating the bot does not require
  Safe owner changes.
- **Custom modules are not banned for other workflows.** Roles is retained
  as a fallback for venues that don't justify a dedicated module.

---

## Mandatory invariants for any Auto-Rebalancer authority

Every module under `src/` MUST preserve these — verified by audit and by
fork-tests under `test/`:

| Invariant | Value |
|---|---|
| operation | `Call` only — never `DelegateCall` |
| value | `0` unless protocol genuinely requires native ETH (Lido `submit`) |
| target of Safe call | one of `target` (protocol) or `asset` (ERC-20) immutables |
| recipient parameter | bound `safe` in calldata |
| amount measurement | `balanceOf` delta on the asset (or stETH for Lido stake) |
| allowance hygiene | reset → set → call → reset (USDT-safe) for ERC-20 deposits |
| Safe owner / threshold / module / guard / fallback writes | forbidden |
| MultiSend | forbidden (avoided by single execTransactionFromModule per step) |

### Caller authorisation

- `rebalancerBot` immutable: the off-chain Auto-Rebalancer signer.
- Safe owner allowlist: read live from `IOwnerManager(safe).isOwner(...)`.

### Anti-sprawl rule

If the total enabled-module count on a given Safe exceeds ~20, migrate to a
single audited `RebalancerExitRouter` module whose only privileged Safe
seat is the router itself and that staticcalls per-protocol adapters for
validation. Per-protocol adapters in that pattern MUST NOT be independently
enabled modules.

For the current product cadence (monthly new venue at most, ~10 supported
protocols), the per-module pattern stays well inside the anti-sprawl cap.

---

## Differences vs `defi-withdrawal-safe-modules`

| Property | `defi-withdrawal-safe-modules` | `auto-rebalancer-safe-modules` |
|---|---|---|
| Safe type | 2-of-2 joint curator (P2P + Edge) | 1-of-1 end-user Safe |
| Funds held in | Mellow Subvault, controlled by the Safe | The Safe directly |
| Outer call shape | `Subvault.call(target, 0, innerData, ONCHAIN_COMPACT)` | `execTransactionFromModule(target, value, data, Call)` |
| Mellow Verifier preflight | yes | no — no Subvault |
| Asymmetric threshold | 2-of-2 deposit / 1-of-2 withdraw | none — both 1-of-N |
| `rebalancerBot` immutable | n/a (only Safe owners may invoke) | yes (separate from owners) |
| Direction coverage | withdrawal only | **deposit + withdrawal** |
| Protocols | Aave V3, Sparklend, Compound V3, Sky, Spark, Fluid, Morpho | Same **plus Maple, Lido, Ethena** |
| Recipient pinned to | Subvault | Safe |

The two repos are sister projects implementing the same defensive philosophy
in different threat models. They do not share Solidity code but share the
pattern, ABI vocabulary, and event/error idioms.

---

## Consequences

### Positive

- **Audit clarity.** Each module is one of {AaveV3Deposit, AaveV3Withdrawal,
  CompoundV3Deposit, CompoundV3Withdrawal, Erc4626Deposit, Erc4626Withdrawal,
  MapleRequestRedeem, MapleRedeem, LidoStEthDeposit,
  LidoStEthWithdrawalRequest, EthenaSUSDeCooldown, EthenaSUSDeUnstake} or a
  thin named subclass. Reviewable as straight-line Solidity in well under
  one hour each.
- **Misconfiguration surface shrinks.** Recipient pinned by Solidity, not
  DSL. Allowance hygiene baked into the deposit module. Same-address mistakes
  surfaced at deployment, not call time.
- **Per-venue blast radius.** A bug in one module is `disableModule(addr)`
  away from being neutralised; cannot cascade.
- **Bot-revocation safety.** Rotating the `rebalancerBot` = deploy new modules
  and `disableModule` old ones. No owner-key changes required.
- **Compatible with Protection Layer.** When the Safe also has a Protection
  Layer SafeTxGuard installed, the module path still flows through
  `execTransactionFromModule` — the guard sees the call and can pre-screen
  it just as it would for MPC paths. Defense in depth.

### Negative

- **Onboarding latency per new venue:** `develop → audit → deploy → enable on
  Safe`. Acceptable for monthly cadence, painful for weekly. The expected
  cadence here is monthly.
- **More enabled modules per Safe.** `getModules()` returns a longer list.
  Mitigated by standardised event schema across modules and the future
  `RebalancerExitRouter` migration (anti-sprawl rule).
- **No central policy diff.** Reviewing a Safe's authority surface means
  reading N module deployment configs rather than one policy file.
  Mitigated by a `modules.json` deployment manifest per Safe.

### Neutral / requires discipline

- Each new module is a privileged Safe-bypass path. The same suspicion that
  applies to enabling Roles applies to enabling a custom module — and applies
  N times here. The ~30-minute per-instance audit must actually happen.
- Templates must be locked (non-upgradeable, no admin). If upgradeability
  were ever introduced, the upgrade path would dominate audit risk.

---

## Alternatives Considered

### Alternative A — Zodiac Roles Modifier as the sole authority

See "Why not Zodiac Roles Modifier" above. **Retained as a fallback** for
low-stakes venues and pre-audit coverage bridges. When a custom module
exists for a venue, Roles MUST NOT also authorise that venue.

### Alternative B — Many nested Safes

Threshold nesting alone does not give function-level deposit-vs-withdrawal
separation; it still requires a module/guard/router to decide which
functions each nested Safe may execute. It also multiplies queues, signers,
and incident-response complexity. Useful only at a different layer (Safe
owner can itself be an MPC quorum), not as the rebalancer authority.

### Alternative C — MPC custody (Fireblocks, Fordefi, BitGo, Copper) as the authority layer

This is the recommended path **when the user already uses MPC custody**.
See the Protection Layer prototype. The custom-modules path documented
here is specifically for end users who chose a Safe smart account
instead.

### Alternative D — Single `EmergencyExitRouter` / `RebalancerRouter` module with per-protocol adapters

Equivalent security properties at the current ~10-protocol scale with extra
glue code. **Deferred** to the migration triggered by the anti-sprawl rule
once enabled-module count grows past ~20.

---

## Implementation reference

All concrete modules extend one of three audit targets:

- [`src/base/BaseRebalancerModule.sol`](../src/base/BaseRebalancerModule.sol)
  — auth, Safe execution helper, balance-read helper.
- [`src/base/BaseDepositModule.sol`](../src/base/BaseDepositModule.sol) —
  approve → supply → re-zero pattern, balanceOf-delta measurement.
- [`src/base/BaseWithdrawalModule.sol`](../src/base/BaseWithdrawalModule.sol)
  — single-call withdraw / redeem, balanceOf-delta measurement.

ERC-4626 protocols additionally extend
[`Erc4626DepositModule`](../src/base/Erc4626DepositModule.sol) /
[`Erc4626WithdrawalModule`](../src/base/Erc4626WithdrawalModule.sol).

Per-protocol bespoke modules:

| Protocol | Direction | Module | Notes |
|---|---|---|---|
| Aave V3 / Sparklend | deposit | `AaveV3DepositModule` | `Pool.supply(asset, amount, safe, 0)` |
| Aave V3 / Sparklend | withdrawal | `AaveV3WithdrawalModule` | `Pool.withdraw(asset, amount, safe)` |
| Compound V3 | deposit | `CompoundV3DepositModule` | `Comet.supplyTo(safe, asset, amount)` |
| Compound V3 | withdrawal | `CompoundV3WithdrawalModule` | `Comet.withdrawTo(safe, asset, amount)` |
| Sky / Spark Sav / Fluid / Morpho / Maple / Ethena deposit | deposit | `Erc4626DepositModule` (+named wrappers) | `vault.deposit(amount, safe)` |
| Sky / Spark Sav / Fluid / Morpho | withdrawal | `Erc4626WithdrawalModule` (+named wrappers) | `vault.redeem(shares, safe, safe)` |
| Maple | request redeem | `MapleRequestRedeemModule` | `pool.requestRedeem(shares, safe)` |
| Maple | redeem (after queue) | `MapleRedeemModule` | `pool.redeem(shares, safe, safe)` |
| Lido stETH | deposit | `LidoStEthDepositModule` | `stETH.submit{value: amount}(referral=0)` |
| Lido stETH | withdrawal request | `LidoStEthWithdrawalRequestModule` | `queue.requestWithdrawals([amount], safe)` |
| Ethena sUSDe | cooldown | `EthenaSUSDeCooldownModule` | `sUSDe.cooldownShares(shares)` |
| Ethena sUSDe | unstake | `EthenaSUSDeUnstakeModule` | `sUSDe.unstake(safe)` after cooldown |

---

## References

- Sister repo: [`defi-withdrawal-safe-modules`](../../defi-withdrawal-safe-modules/) — Mellow-curator-Safe variant, withdrawal-only.
- [Safe v1.5.0 ModuleManager](https://github.com/safe-global/safe-smart-account/blob/v1.5.0/contracts/base/ModuleManager.sol).
- [Zodiac Roles Modifier v2](https://docs.roles.gnosisguild.org/) — the alternative kept as a fallback.
- P2P Protection Layer prototype: [`p2p_protection_layer_all_screens.html`](../../rosetta/p2p_protection_layer_all_screens.html) — MPC-custody equivalent of this on-chain authorisation surface.
- Comparison memo: [`Compare-P2P-modules-with-Rosetta.md`](../../rosetta/Compare-P2P-modules-with-Rosetta.md).
