# `auto-rebalancer-safe-modules` vs Rosetta — Technical Comparison

> Two implementations of the same product idea: **a non-custodial off-chain
> bot that reallocates an end-user's stablecoins across yield venues without
> ever taking custody.** They solve the same problem on different account
> substrates with different per-protocol topologies.
>
> Sources:
> - This repo: `src/`, [`docs/ADR.md`](ADR.md), [`docs/IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md).
> - Rosetta: [`../../rosetta/ABOUT.md`](../../rosetta/ABOUT.md) — reconstructed
>   from `rosetta-docs` + the verified on-chain `MorphoProxy` source recovered
>   from HyperEVMScan at `0xAf49B5164832Dfd3501fB8B56c9EcD1e548D730E`.
> - Adjacent: [`../../rosetta/Compare-P2P-modules-with-Rosetta.md`](../../rosetta/Compare-P2P-modules-with-Rosetta.md)
>   — P2P Safe+Roles+Superform pattern vs Rosetta. This document is the
>   third leg of that triangle.

---

## 1. TL;DR

| | **This repo** | **Rosetta** |
|---|---|---|
| Account substrate | **Safe v1.5.0 + custom Safe modules** | **ERC-4337 / ERC-7579 modular account + Smart Sessions validator** |
| Per-user contracts | 1 Safe + N small per-protocol modules | 1 smart account; protocol execution via shared singleton (`MorphoProxy`/`AaveProxy`) |
| Authorisation primitive | Per-module `(safe, target, asset, rebalancerBot)` immutables + live `isOwner` lookup | Per-account Smart Sessions permission tree (target+selector+param conditions), signed by user once at install |
| Protocol coverage | **Aave V3, Sparklend, Compound V3, Sky, Spark, Fluid, Morpho, Maple, Lido, Ethena** | Morpho + Aave |
| Direction | **Deposit + withdrawal**, plus multi-phase (Maple queue, Lido withdrawal queue, Ethena cooldown) | Deposit + redeem (synchronous) + reallocate |
| Asset surface | USDC, USDT, USDS, DAI, USDe, ETH↔stETH | USDC, USDT0 |
| Chains | Ethereum mainnet (only one configured; pattern is chain-agnostic) | HyperEVM + Base |
| Gas | User-paid (Safe tx) | Paymaster-sponsored |
| Recipient pinning | Solidity-baked in module's `_buildInnerCall` | Smart Sessions param-condition policy |
| Mature substrate | Safe v1.5 (battle-tested, billions in AUM) | ERC-7579 + Smart Sessions (newer, audited reference impl) |
| Built-in risk product | None | Circular |

The big architectural delta is the **account substrate** (Safe vs 4337/7579).
The big *similarities* are the **product shape** (non-custodial bot routing
within an explicit allow-list) and the **defense-in-depth philosophy**
(multiple structural barriers, not a single policy).

Where this repo sits in the broader landscape: **same family as P2P
Strategy Delegation** (Safe + Zodiac Roles + per-client `P2pSuperformProxy`)
— compiled-Solidity scoped delegation, not policy-DSL scoped delegation —
but with **per-protocol custom modules instead of Roles** for the security
reasons recorded in [`ADR.md`](ADR.md).

---

## 2. Account-substrate comparison

### This repo: Safe v1.5 + custom modules

```
┌──────────────────┐
│ Owner EOA        │
└────────┬─────────┘
         │ owns
         ▼
┌────────────────────────────────────────────────────────┐
│ User's Safe v1.5.0                                     │
│  - Funds: USDC, USDT, …, aTokens, vault shares,        │
│           stETH, sUSDe, withdrawal NFTs                │
│  - Enabled modules (per-protocol, per-direction):      │
│     · AaveV3DepositModule                              │
│     · AaveV3WithdrawalModule                           │
│     · MorphoVaultDepositModule (Steakhouse USDC)       │
│     · MorphoVaultWithdrawalModule (Steakhouse USDC)    │
│     · LidoStEthDepositModule                           │
│     · MapleRequestRedeemModule                         │
│     · MapleRedeemModule                                │
│     · EthenaSUSDeCooldownModule                        │
│     · …                                                │
└────────┬───────────────────────────────────────────────┘
         │ rebalancerBot → module.deposit(amount) →
         │ module.execTransactionFromModule(target, value, data, Call)
         ▼
[Protocol contracts: Aave Pool, Comet, MetaMorpho, Fluid, Maple Pool,
 stETH, Lido WithdrawalQueue, sUSDe — all live on Ethereum mainnet]
```

The bot's authority is conferred by *each* enabled module's
`rebalancerBot` immutable, plus a live `isOwner(msg.sender)` lookup that
preserves an OWNER manual fallback path.

### Rosetta: ERC-4337 + ERC-7579 + Smart Sessions

```
┌─────────────────────────────────────┐
│ Privy embedded wallet OR external   │
│ EOA (MetaMask / Coinbase / Rainbow) │
└──────────────┬──────────────────────┘
               │ signs once at install
               ▼
┌────────────────────────────────────────────────────────┐
│ User's ERC-7579 modular smart account (per chain)      │
│  - K1Validator(owner = main EOA) — manual fallback     │
│  - SmartSessions validator                             │
│      └─ Permission(sessionSigner = Rosetta backend) {  │
│           Action(MorphoProxy, deposit.selector, …)     │
│           Action(MorphoProxy, redeem.selector, …)      │
│             receiver == owner_eoa                      │
│           Action(MorphoProxy, reallocate.selector, …)  │
│           Action(USDC/USDT0, approve.selector, …)      │
│             spender ∈ {MorphoProxy, AaveProxy}         │
│         }                                              │
│  - Funds: USDC, USDT0, MetaMorpho shares, aTokens      │
└──────────────┬─────────────────────────────────────────┘
               │ bot signs UserOp → bundler → EntryPoint →
               │ SmartSessions.validateUserOp → execute
               ▼
┌────────────────────────────────────────────────────────┐
│ MorphoProxy / AaveProxy (singleton per chain, whitelist│
│ - assetVaultWhitelist[USDC][steakUSDC] etc.            │
│ - 0.0001 % reallocation fee, same-block guard          │
│ → Morpho / Aave underlying                             │
└────────────────────────────────────────────────────────┘
```

The bot's authority is conferred by the user's Smart Sessions install
(one signature) — a policy tree that gates every UserOp the bot tries to
submit. Defense in depth: the policy AND the proxy whitelist both apply
to every call.

---

## 3. Authorisation deep dive

### 3.1 Where the rules live

| | This repo | Rosetta |
|---|---|---|
| Allowlist of `(target, selector)` pairs | Implicit per-module deployment (each module is bound to one target + one selector via `_buildInnerCall`) | Explicit in the Smart Sessions permission tree (`Action` array) |
| Allowlist of asset(s) | `asset` immutable per module | `ParamCondition` on `asset` argument of `deposit`/`redeem`/`reallocate` |
| Allowlist of vaults/markets | `target` immutable per module; admin maintains `assetVaultWhitelist` on the singleton proxy | `ParamCondition` on `vault` / `market` argument |
| Recipient pin (`onBehalfOf`/`to`/`receiver`) | Solidity literal in `_buildInnerCall` (`safe` immutable) | `ParamCondition` on the recipient argument: `arg == owner_eoa` |
| Who-can-call | `msg.sender == rebalancerBot \|\| isOwner(msg.sender)` checked in `_checkAuthorized` | Bundler-validated ECDSA signature against the session signer pubkey stored in the permission |
| Live owner lookup | Yes (Safe `IOwnerManager.isOwner`) | Indirect — installing a new K1Validator or rotating owner is a separate user-signed UserOp |

The two systems express isomorphic constraints; what differs is the
*encoding*: this repo encodes them in **compiled Solidity**, Rosetta
encodes them in a **policy tree of action contracts**.

### 3.2 What this means for misconfiguration risk

- **This repo**: the receipient pin is a Solidity literal. To change it
  you would have to redeploy the module — the runtime cannot change it.
  Allowance hygiene is bundled into the deposit module (approve(0) →
  approve(amount) → supply → approve(0) is one external call); the bot
  cannot leave a hot allowance behind even if it crashes mid-sequence.
- **Rosetta**: the recipient pin is a param-condition policy. Mis-encoding
  the byte offset, or wiring a permissive `SudoPolicy()` to the wrong
  Action, defeats the constraint at install time and the EntryPoint will
  happily wave UserOps through. Approve hygiene must be expressed across
  *two* UserOps (approve + supply) unless the bot uses an ERC-7579
  multicall — meaning a backend crash mid-sequence can leave an allowance.

The flip side: changing the policy is a user-signed UserOp (cheap, ~50k
gas, no redeploy). Changing this repo's authorised set is a per-module
deployment + `enableModule` Safe tx (more expensive in gas, but matched
to the much-less-frequent "I want to onboard a new venue" event).

### 3.3 Revocation

| | This repo | Rosetta |
|---|---|---|
| Revoke a single venue | `safe.disableModule(prev, mod)` — one owner-signed Safe tx | `SmartSessions.disableSession(permId)` or edit policy — one owner-signed UserOp |
| Revoke the entire bot | `disableModule` every per-protocol module | One call disables the session for all venues at once |
| Rotate the bot key | Deploy new modules with new `rebalancerBot` immutable, `enableModule`, then `disableModule` the old ones | Update Smart Sessions with the new session signer key |

This repo's "revoke entire bot" path is operationally heavier (N owner
signatures for N modules). Mitigated in production by deploying a
`bot-killswitch` script that batches the disables, or by adopting the
anti-sprawl rule from [`ADR.md`](ADR.md) (single `RebalancerExitRouter`
module above ~20 enabled modules).

---

## 4. Per-protocol surface

| Protocol | This repo | Rosetta |
|---|---|---|
| **Aave V3** | `AaveV3DepositModule` + `AaveV3WithdrawalModule` (USDC, USDT) | `AaveProxy` (singleton, USDC/USDT0 only); whitelist enforced via `assetMarketWhitelist` |
| **Sparklend** | `SparklendDepositModule` + `SparklendWithdrawalModule` (USDS, USDT) | Not supported |
| **Compound V3** | `CompoundV3DepositModule` + `CompoundV3WithdrawalModule` (USDC, USDT) | Not supported |
| **Sky Savings** | `SkySavingsUsdsDepositModule` + `SkySavingsUsdsWithdrawalModule`; `SkyDsrDepositModule` + `SkyDsrWithdrawalModule` | Not supported |
| **Spark Savings** | `SparkSavingsDepositModule` + `SparkSavingsWithdrawalModule` | Not supported |
| **Fluid** | `FluidLendDepositModule` + `FluidLendWithdrawalModule` (fUSDC, fUSDT) | Not supported |
| **Morpho (MetaMorpho)** | `MorphoVaultDepositModule` + `MorphoVaultWithdrawalModule` (Steakhouse USDC/USDT, Gauntlet USDC Prime/Core) | `MorphoProxy` (singleton, ERC-4626 surface; whitelist enforced per (asset, vault) pair). Recovered source: [`onchain-source/00_unknown_0.sol`](../../rosetta/onchain-source/00_unknown_0.sol) |
| **Maple** | `MapleDepositModule` + `MapleRequestRedeemModule` + `MapleRedeemModule` (syrupUSDC, syrupUSDT — full request → process → redeem cycle) | Not supported |
| **Lido stETH** | `LidoStEthDepositModule` (ETH→stETH via `submit`) + `LidoStEthWithdrawalRequestModule` (stETH→queue NFT) | Not supported |
| **Ethena sUSDe** | `EthenaSUSDeDepositModule` + `EthenaSUSDeCooldownModule` + `EthenaSUSDeUnstakeModule` (full cooldown lifecycle) | Not supported |

This repo covers ~5× the protocol surface and supports multi-phase
withdrawals natively. Rosetta is narrower-but-deeper on Morpho/Aave with
purpose-built infrastructure around them (Indexer, Circular).

---

## 5. Lifecycle flow comparison — depositing USDC into a MetaMorpho vault

### This repo

```
1. Bot signs no transactions itself; backend calls into the module:
       module.deposit(100_000e6)
   - module._checkAuthorized()              // msg.sender == rebalancerBot? OK.
   - safe.execTransactionFromModule(USDC, 0, IERC20.approve(target, 0))
   - safe.execTransactionFromModule(USDC, 0, IERC20.approve(target, amount))
   - safe.execTransactionFromModule(target, 0, IERC4626.deposit(amount, safe))
   - safe.execTransactionFromModule(USDC, 0, IERC20.approve(target, 0))
   - emit DepositExecuted(rebalancerBot, 100_000e6, 100_000e6)

2. Shares are now in safe.balanceOf(steakUSDC).
3. Asset balance reduction is the ground-truth measurement returned by deposit().
```

Four Safe-driven CALLs in sequence, all `operation = Call`, value 0, USDT-safe.
Gas: ~280-450k depending on protocol (multiple SLOADs per Safe call).

### Rosetta

```
1. Bot signs UserOperation 1:
       UserOp { callData: execute(USDC, 0,
            IERC20.approve(MorphoProxy, amount)) }
       signed by session signer.
   - EntryPoint validates SmartSessions.validateUserOp:
       - sig OK
       - Action(USDC, approve.selector, spender ∈ {MorphoProxy}) — OK
   - smart_account executes USDC.approve(MorphoProxy, amount).

2. Bot signs UserOperation 2:
       UserOp { callData: execute(MorphoProxy, 0,
            MorphoProxy.deposit(steakUSDC, USDC, amount, "")) }
       signed by session signer.
   - EntryPoint validates SmartSessions: Action matches → OK.
   - MorphoProxy:
       - same-block guard check
       - assetVaultWhitelist[USDC][steakUSDC] check
       - safeTransferFrom(smart_account, MorphoProxy, amount)
       - safeIncreaseAllowance(steakUSDC, amount)
       - IERC4626(steakUSDC).deposit(amount, smart_account)
       - emit Deposit(smart_account, steakUSDC, amount, shares)

3. Paymaster pays for both UserOps.
```

Two UserOps with paymaster sponsorship; the second one passes through
**three** authorization layers (Smart Sessions, MorphoProxy whitelist,
MorphoProxy same-block guard). Defense in depth — but the cost is the
two-UserOp split, which introduces a window between approve and deposit
where the backend could crash and leave a hot allowance. Rosetta
mitigates this with a tight retry loop and the policy's spender constraint
(approve is only allowed against MorphoProxy/AaveProxy, both of which are
trusted Rosetta-controlled contracts).

This repo bundles the allowance dance into one external call: less defense
in depth (single Solidity contract enforces all invariants) but stronger
atomicity guarantees (allowance reset is guaranteed even on rollback,
since the whole sequence reverts atomically).

---

## 6. Withdrawal destination — the "funds can only return to the user" property

### This repo

`_buildInnerCall` always sets the recipient parameter to the `safe`
immutable. Examples:

```solidity
// AaveV3WithdrawalModule
abi.encodeCall(IAaveV3Pool.withdraw, (asset, amount, safe));
//                                              ^^^^ pinned in Solidity

// Erc4626WithdrawalModule
abi.encodeCall(IERC4626Min.redeem, (shares, safe, safe));
//                                          ^^^^  ^^^^ pinned in Solidity

// CompoundV3WithdrawalModule
abi.encodeCall(IComet.withdrawTo, (safe, asset, amount));
//                                  ^^^^ pinned in Solidity
```

Funds land back in the Safe. From there, the OWNER must sign a
single-of-N Safe tx (`safe.execTransaction(USDC.transfer, owner_eoa, amount)`)
to send them onward. **Two-step exit by construction.**

### Rosetta

`MorphoProxy.redeem(vault, asset, receiver, shares, _)` accepts an
arbitrary `receiver` at the contract level. The constraint `receiver ==
owner_eoa` lives **only** in the Smart Sessions param-condition policy
of the user's smart account.

Funds land directly at the owner EOA in a single UserOp. **One-step exit
by policy.**

### Comparison

| Property | This repo | Rosetta |
|---|---|---|
| Defense layers on "withdrawals only return to owner" | 1 — module Solidity | 1 — Smart Sessions policy |
| Single-step exit to EOA | No (lands in Safe first) | Yes |
| Funds idle in a bot-accessible contract during exit | Yes (briefly in Safe, but bot's modules cannot withdraw to non-self destinations) | No |
| Risk if the only defense layer is mis-configured | The module's `_buildInnerCall` returns the wrong recipient — must be a deployment bug, would be caught by the test harness's `safe.balance` assertions | The policy's `receiver` param condition is missing/permissive — install-time misconfiguration |

This repo's pattern is **safer by default** because funds naturally flow
into the user's contract and an extra owner-signed transfer is needed to
exit. Rosetta's pattern is **more ergonomic** because the redeem call
delivers funds straight to the EOA in one step, but a single policy bug
removes the entire safeguard.

For an institutional flow the two-step exit is a feature; for retail UX
the one-step exit is a feature. Different optimal points.

---

## 7. Multi-phase protocols

This repo natively supports protocols whose withdrawal is not a single
synchronous redemption. Each phase is a separate module with one entry
function:

| Protocol | Phase 1 | Phase 2 (after queue/cooldown) |
|---|---|---|
| Maple | `MapleRequestRedeemModule.requestRedeem(shares)` | `MapleRedeemModule.withdraw(shares)` after pool delegate `processRedemptions` |
| Lido | `LidoStEthWithdrawalRequestModule.requestWithdrawal(amount)` mints NFT | (claim out of scope — multi-day Lido oracle finalisation; the Safe simply owns the NFT) |
| Ethena | `EthenaSUSDeCooldownModule.cooldown(shares)` | `EthenaSUSDeUnstakeModule.unstake()` after `cooldownDuration` |

Each module pins the relevant recipient/owner in calldata
(`pool.requestRedeem(shares, safe)`, `queue.requestWithdrawals([amt], safe)`,
`sUSDe.unstake(safe)`). The bot orchestrates the wait-and-claim across
modules; the user's authorisation is granted per phase and revocable per
phase.

Rosetta has no multi-phase support today — its supported protocols
(Morpho, Aave) only have synchronous redemption.

---

## 8. Asset surface

| Asset class | This repo | Rosetta |
|---|---|---|
| USD stablecoins | USDC, USDT, USDS, DAI, USDe | USDC, USDT0 |
| ETH staking | stETH (deposit + queue request) | ✗ |
| Synthetic stables | USDe → sUSDe (with cooldown) | ✗ |
| Multi-LP collateral | Maple syrupUSDC / syrupUSDT (with permission gating) | ✗ |
| Native ETH | Yes (Lido `submit{value: amount}(0)`) | ✗ |

This repo covers the full P2P low-risk blue-chip universe plus three new
verticals (Maple, Lido, Ethena). Rosetta's narrower scope is by design —
it focuses on routing between Morpho and Aave specifically.

---

## 9. Operational + economic comparison

| Dimension | This repo | Rosetta |
|---|---|---|
| Per-user setup cost | Deploy Safe (1 user tx) + deploy N modules + N×`enableModule` (per protocol, batched by user as one Safe tx) | Deploy smart account at first UserOp + install Smart Sessions (one user signature; gas paymaster-sponsored) |
| Per-user storage footprint on chain | 1 Safe + N module contracts (~5KB each) | 1 smart account (singleton-pattern in 7579 implementations is small; ERC-1967 proxy ~50 bytes + ref to implementation) |
| Per-deposit gas cost | ~280-450k (multiple Safe-driven calls per protocol) | ~150-300k for the deposit UserOp; paymaster pays |
| User pays gas? | Yes | No (paymaster) |
| Per-rebalance fee | None (this repo only exposes the module surface; fees would be off-chain) | 0.0001 % on `reallocate` (paid in underlying to `feeRecipient`) |
| Onboarding a new venue | Deploy + audit + `enableModule` per user (monthly cadence target) | Admin whitelists vault on `MorphoProxy` + user signs session-policy upgrade (daily cadence) |
| Multi-chain | Single repo, deploy per chain (Safe v1.5 + module code) | First-class — one smart account per chain, one MorphoProxy per chain |
| Block-level data infrastructure | Not in scope | Built-in Indexer (every-block APY pipeline) + Circular risk product |

---

## 10. Where each shines

### This repo (Safe + custom modules) wins at

1. **Defense in depth via Solidity literals.** Recipient pins, asset
   pins, target pins all come from immutables — to violate them you
   must redeploy the module, which is a separately-audited event. No
   DSL byte-offset class of bug exists.
2. **Allowance hygiene atomicity.** approve→supply→re-zero is one
   external call. A backend crash mid-sequence reverts the whole thing.
3. **Multi-phase protocol coverage** that Rosetta doesn't (yet) support.
4. **Mature substrate.** Safe v1.5 has billions in AUM, dozens of
   audits, mature multisig tooling, working with hardware wallets and
   institutional MPC providers (Fireblocks etc. all support Safe).
5. **Per-module blast radius.** A bug in `MorphoVaultDepositModule` is
   `disableModule(addr)` away from neutralisation and cannot affect
   the `AaveV3WithdrawalModule` or any of the other 24 modules.

### Rosetta (4337 + Smart Sessions + singleton proxies) wins at

1. **Onboarding velocity.** Adding a new MetaMorpho vault is an admin
   whitelist call + a one-tap user policy upgrade. No per-user
   deployment, no audit gate (the proxy is audited; new vaults inherit
   that).
2. **Gas economics.** Paymaster-sponsored; user pays nothing. The advertised
   APY is the realised APY.
3. **One-tap user setup.** Privy auth + auto-deploy at first
   transaction + bundled Smart Sessions install in the same UserOp.
4. **Block-level data infrastructure.** Indexer + Circular ratings are
   real product features, not afterthoughts.
5. **Direct-to-EOA exit ergonomics.** Redeem sends straight to the
   owner EOA in one step.
6. **Cross-chain by construction.** Same architecture on HyperEVM and
   Base; same smart account address (counterfactual) across chains.

### Both share

- Non-custodial: funds in a user-owned contract, never sit at the bot.
- Manual fallback: user's owner key can always sign and exit without bot.
- Revocable: user can disable the bot at any time with one signed
  transaction.
- Defense by allow-list, not by trusting the bot.

---

## 11. When to pick which

| Scenario | Choice |
|---|---|
| User is a treasury / institution already on Safe (with hardware wallet, MPC signers, etc.) | **This repo** — keeps their existing Safe; modules slot in without changing custody. |
| User is retail, wants no gas / no setup friction, doesn't care about a specific account type | **Rosetta** — Privy auth, paymaster-sponsored, single onboarding tap. |
| Product needs to support 10+ heterogeneous protocols including queues / cooldowns / ETH staking | **This repo** — multi-phase modules are first-class; Rosetta would need a substantial proxy expansion. |
| Product wants block-level APY display and per-vault risk ratings as a UI feature | **Rosetta** (or build the Indexer/Circular analog yourself if going with this repo). |
| Highest-assurance withdrawal destination lock | **This repo** — two-step exit by construction (vault → Safe → owner) makes mis-policy harder to weaponise. |
| Fastest "onboard a new MetaMorpho vault" cycle | **Rosetta** — admin whitelist + user signs policy upgrade; this repo needs a per-vault module deployment + audit. |

For an internal product like P2P's Auto-Rebalancer, the natural mapping is:

- **MPC custody (Fireblocks/Fordefi/BitGo/Copper)** users → custodian
  policy engine + Protection Layer webhook (see `p2p_protection_layer_all_screens.html`).
- **Safe (smart account, no MPC)** users → **this repo**.
- **Privy embedded wallet users** → Rosetta-style ERC-7579 + Smart
  Sessions (parallel product surface).

Three substrates, one product idea, different optimal points per
substrate. This repo is the Safe leg of that triple.

---

## 12. Could each be ported to the other's substrate?

### Porting this repo's modules onto a 4337/7579 smart account

Yes, with substantial restructuring:

- Replace `BaseRebalancerModule` (auth + `execTransactionFromModule`)
  with a 7579 executor module that drives the account's
  `executeFromExecutor`. The internal API would be ~identical.
- Replace the immutable `rebalancerBot` with a Smart Sessions
  permission tree per protocol.
- Compile-time recipient pinning still applies; the protocol-specific
  `_buildInnerCall` files are 100 % portable.
- Lose the OWNER live-`isOwner` fallback unless an analogous 7579
  validator is installed.

Net effect: a 4337 version of this repo would have the same audit
shape and the same Solidity-pinned recipient/asset/target invariants,
plus paymaster sponsorship. The trade is Safe's maturity for 7579's
newer-but-more-flexible substrate.

### Porting Rosetta's pattern onto Safe v1.5

Closer to what this repo already is. The mechanical translation:

- Replace Smart Sessions policy with Zodiac Roles policy + one
  `MorphoProxy` per Safe (or a shared singleton).
- Replace per-action param conditions with Roles param guards.
- Drop the paymaster (Safe execs are user-paid).
- Drop the singleton-proxy fee mechanism, OR add it back via a fee-aware
  wrapper Safe module.

The result is essentially "P2P Strategy Delegation"'s pattern — see the
[adjacent comparison memo](../../rosetta/Compare-P2P-modules-with-Rosetta.md).
Functionally equivalent; loses paymaster sponsorship and the unified
Indexer; gains the maturity and multi-sig ergonomics of Safe.

---

## 13. Conceptual map

If you slot all three in one taxonomy (this repo / Rosetta / P2P
Strategy Delegation), you get:

```
                       USER SUBSTRATE
                  ┌────────────────────────────────┐
                  │ Safe v1.5 + Zodiac modules     │   ◀─── this repo
                  │   + per-protocol custom modules│        (modules-as-policy)
                  ├────────────────────────────────┤
                  │ Safe v1.5 + Zodiac Roles       │   ◀─── P2P Strategy Delegation
                  │   + P2pSuperformProxy          │        (Roles-as-policy + per-Safe Superform proxy)
                  ├────────────────────────────────┤
                  │ ERC-7579 modular account       │   ◀─── Rosetta
                  │   + Smart Sessions policy      │        (Smart-Sessions-as-policy + singleton MorphoProxy)
                  │   + Privy auth + Paymaster     │
                  └────────────────────────────────┘
```

All three encode the same authorisation primitive
(`{target, selector, paramConditions}` ANDed conjuncts) in three
different substrates with three different operational tradeoffs.

The choice between them is overwhelmingly **about substrate ergonomics,
not security model.** Pick by:

- Where the user already is (Safe / 7579 / MPC),
- Whether gas sponsorship is a product requirement,
- How fast the venue catalogue churns,
- How many protocols need multi-phase semantics.

For an Auto-Rebalancer product wanting to support Safe-using customers
on Ethereum mainnet across the largest sustainable yield surface
(including Maple, Lido, Ethena), **this repo is the answer.** For the
same product targeting retail Privy users on Base/HyperEVM at lower
fees, Rosetta's pattern is the answer.

---

## 14. References

- [`ADR.md`](ADR.md) — the architectural decision recorded in this repo.
- [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) — full route table and per-protocol mapping.
- [`../../rosetta/ABOUT.md`](../../rosetta/ABOUT.md) — Rosetta architecture reconstructed from docs + recovered `MorphoProxy` source.
- [`../../rosetta/Compare-P2P-modules-with-Rosetta.md`](../../rosetta/Compare-P2P-modules-with-Rosetta.md) — sister comparison: P2P Strategy Delegation (Safe + Roles + Superform) vs Rosetta.
- [`../../defi-withdrawal-safe-modules/docs/ADR.md`](../../defi-withdrawal-safe-modules/docs/ADR.md) — original "custom modules over Roles" reasoning that this repo extends to deposit + multi-phase.
- [`../../rosetta/p2p_protection_layer_all_screens.html`](../../rosetta/p2p_protection_layer_all_screens.html) — the MPC-substrate variant of this product (Fireblocks / Fordefi / BitGo / Copper).
