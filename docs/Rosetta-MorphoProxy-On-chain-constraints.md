# On-chain constraints in Rosetta's `MorphoProxy` that we don't replicate

> Source: the verified Solidity recovered from HyperEVMScan for the
> Rosetta execution contract at `0xAf49B5164832Dfd3501fB8B56c9EcD1e548D730E`
> (HyperEVM). Mirror: [`../../rosetta/onchain-source/00_unknown_0.sol`](../../rosetta/onchain-source/00_unknown_0.sol).

---

## Direct answers to the three architecture questions

### 1. Is the constraint gap because we don't have an analog of `MorphoProxy`?

**Yes, partially.** Rosetta inserts a singleton execution proxy between the
user's smart account and the protocol; we route the Safe directly to the
protocol. Every constraint enumerated below lives on that intermediate
proxy. Our modules carry a *different* set of invariants in Solidity, but
some of Rosetta's invariants have no home in our 2-tier topology and would
need to be re-expressed inside individual modules.

The remaining constraints are not architecture-bound at all — they are
choices Rosetta made to support a **shared singleton serving every user**
(routing fee, central pause, sortable address-list proof, central whitelist
governance). Our **per-user, per-module deployment** model makes most of
those choices either unnecessary or relocated to the Safe owner's domain.

### 2. Does Rosetta call `MorphoProxy` instead of `MetaMorpho` directly from their smart account?

**Yes.** Rosetta's smart account never calls a Morpho vault directly. The
flow is always:

```
SmartAccount  ─Smart Sessions validates UserOp──▶  MorphoProxy.deposit / redeem / reallocate
                                                       │
                                                       │ MorphoProxy enforces:
                                                       │   - whitelist check
                                                       │   - same-block guard
                                                       │   - reentrancy guard
                                                       │   - pause check
                                                       │   - safeTransferFrom from smart account
                                                       │   - safeIncreaseAllowance to vault
                                                       │   - charges 0.0001% fee on reallocate
                                                       ▼
                                                  MetaMorpho.deposit(amount, smart_account)
                                                  MetaMorpho.redeem(shares, receiver, smart_account)
```

`MorphoProxy` is essentially a thin policy-enforcement layer between the
account and the vault. Vault shares are minted to the smart account
directly (the proxy never holds them between calls).

### 3. Do we call MetaMorpho directly from Safe?

**Yes.** Our `MorphoVaultDepositModule.deposit(amount)` invokes:

```solidity
safe.execTransactionFromModule(
    metaMorphoVault,                                       // target
    0,                                                     // value
    abi.encodeCall(IERC4626.deposit, (amount, safe)),     // direct vault call
    Enum.Operation.Call
);
```

No intermediate contract. The Safe is the `msg.sender` from MetaMorpho's
perspective, and MetaMorpho mints shares directly to the Safe. The module
is **the only policy-enforcement layer** between the bot and the vault.

This means our architecture is **2-tier** (Safe → vault) vs Rosetta's
**3-tier** (smart account → MorphoProxy → vault). The 3rd tier is where
Rosetta does its extra checking.

### Why the difference

| | Rosetta | This repo |
|---|---|---|
| Tiers | 3 (account, proxy, protocol) | 2 (Safe, protocol) |
| Proxy is | shared singleton across all users | n/a |
| Whitelist | global, admin-curated mapping on the proxy | implicit per-module deployment (1 module = 1 route) |
| Fee collection | on the proxy (0.0001 % per reallocate) | none on-chain |
| Pause | global on the proxy | per-module (`disableModule`) |
| Trust assumption | smart-account owners + Rosetta admins (4 roles) | Safe owners only |

---

## Architectural delta in one diagram

```
                           ROSETTA (3-TIER)
   ┌──────────────────┐     ┌───────────────────────┐     ┌────────────────┐
   │ SmartAccount     │ ──▶ │ MorphoProxy (shared)  │ ──▶ │ MetaMorpho     │
   │                  │     │  - whitelist          │     │ vault          │
   │  Smart Sessions  │     │  - same-block guard   │     │                │
   │  policy          │     │  - reentrancy guard   │     │                │
   │                  │     │  - global pause       │     │                │
   │                  │     │  - 0.0001 % fee       │     │                │
   │                  │     │  - 4 admin roles      │     │                │
   └──────────────────┘     └───────────────────────┘     └────────────────┘


                           THIS REPO (2-TIER)
   ┌──────────────────┐                                   ┌────────────────┐
   │ User's Safe      │ ────────────────────────────────▶ │ MetaMorpho     │
   │                  │     execTransactionFromModule     │ vault          │
   │  Per-protocol    │                                   │                │
   │  custom modules: │                                   │                │
   │   - module       │                                   │                │
   │     immutables   │                                   │                │
   │     (target,     │                                   │                │
   │      asset, bot) │                                   │                │
   │   - balance-     │                                   │                │
   │     delta check  │                                   │                │
   │   - allowance    │                                   │                │
   │     hygiene      │                                   │                │
   └──────────────────┘                                   └────────────────┘
```

`MorphoProxy` is the missing middle tier. Everything specific to it in the
table below is, by construction, missing from this repo.

---

## Constraint-by-constraint enumeration

For each on-chain check / mechanism implemented in `MorphoProxy`, this
table records whether we have an equivalent, where it lives if we do, and
whether the absence is a design choice or a gap worth closing.

| # | MorphoProxy mechanism | Implementation in Rosetta | This repo equivalent | Status |
|---|---|---|---|---|
| 1 | `assetVaultWhitelist[asset][vault]` mapping (admin-curated) | `WHITELISTER_ROLE`-gated `whitelistVault` / `removeVault` / batch variants | Implicit: each module is bound to one `(asset, vault)` tuple via immutables; `enableModule` IS the whitelist; `disableModule` IS the removal | **Equivalent** — different mechanism, same effect |
| 2 | Asset/vault binding sanity (`IERC4626(vault).asset() == asset`) at whitelist time | `_whitelistVault` reverts on mismatch | Enforced at module **deployment** (constructor doesn't check, but a wrong `(asset, vault)` pair causes `_buildInnerCall` to fail loudly on first deposit) | **Weaker** — we could add the same constructor check |
| 3 | `lastDepositTimestamp[asset][user]` same-block reallocation guard | Reverts `deposit`/`reallocate` if same block as last action by the same user | **None** | **Gap** — see "Constraints we lack" |
| 4 | `validateData` — pure binary search over a sorted address list, used as an optional proof | Reverts if `target` is not in the caller-provided sorted list | **None** | **Gap (low value)** — see below |
| 5 | Routing fee on `reallocate` (`fee = 1e12 / WAD = 0.0001 %`) | Charged in underlying, sent to `feeRecipient` | **None** — Auto-Rebalancer fee model is off-chain | **By design** |
| 6 | `MAX_FEE = 1e15` immutable cap (0.1 %) | Fee setter reverts above the cap | **N/A** — no fee | **By design** |
| 7 | `setFee(uint256)` admin operation | `DEFAULT_ADMIN_ROLE` gated; `FeeUpdate` event | **N/A** — no fee | **By design** |
| 8 | `setFeeRecipient(address)` admin operation | `FEE_MANAGER_ROLE` gated; `FeeRecipientUpdate` event; zero-address check | **N/A** | **By design** |
| 9 | `pause()` / `unpause()` (Pausable) | `PAUSER_ROLE` can halt deposit/redeem/reallocate for ALL users at once | Per-module `disableModule` on the Safe is the user-side equivalent; **there is no global pause from any operator** | **Different threat model** — see below |
| 10 | `whenNotPaused` modifier on every state-changing function | Reverts if paused | n/a — see #9 | **N/A by design** |
| 11 | `nonReentrant` modifier on deposit / redeem / reallocate | ReentrancyGuard reverts on re-entry into the same proxy | **None** — our modules don't carry a reentrancy guard | **Gap** — see "Constraints we lack" |
| 12 | `safeTransferFrom` for asset pull (USDT-safe) | OpenZeppelin SafeERC20 | Our deposit modules drive the Safe to call `asset.approve(target, 0)` → `approve(target, amount)` → vault `deposit` directly (the vault then pulls). The "USDT requires reset-to-zero before re-approving" quirk is handled by the explicit two-step approve sequence | **Equivalent** — different mechanism, same effect |
| 13 | `safeIncreaseAllowance` to vault | OpenZeppelin SafeERC20 (handles non-bool-returning tokens) | Our modules use `IERC20Min.approve` driven via the Safe; success is checked via the Safe's call success bit, return bool is not decoded — so non-standard tokens are handled. We also reset to 0 at the END of every deposit (Rosetta does not). | **Equivalent or stricter** |
| 14 | Allowance revocation when removing a vault: `_removeVault` calls `IERC20(asset).approve(vault, 0)` | Pre-flip-bit cleanup | We *always* reset allowance to 0 at the end of every deposit, so there is no allowance to clean up at module-disable time. `disableModule` itself doesn't run any code. | **Equivalent** — different timing, same outcome |
| 15 | `VaultAlreadyWhitelisted(asset, vault)` revert on double-whitelist | Self-explanatory | **N/A** — `enableModule` reverts naturally if module already enabled | **Equivalent** |
| 16 | `VaultNotWhitelisted(asset, vault)` revert on call | Self-explanatory | A non-enabled module's `deposit` / `withdraw` is unreachable: it can't drive the Safe at all | **Equivalent** — different mechanism |
| 17 | `AssetMismatch()` revert at whitelist (vault.asset() != asset) | See #2 | Same — depends on deployment hygiene | **Weaker** |
| 18 | `ArrayLengthMismatch()` revert on batch operations | `batchWhitelistVaults` / `batchRemoveVaults` | **N/A** — we don't batch | **By design** |
| 19 | `SameVaultReallocation()` revert in `reallocate` (`fromVault != toVault`) | Self-explanatory | **N/A** — we don't have a `reallocate` function (rebalance is withdrawal + deposit, two separate module calls) | **By design** |
| 20 | `ZeroAddress` / `ZeroAmount` / `ZeroShares` argument checks | Custom errors with specific selectors | All three present in our base modules (`BaseRebalancerModule.ZeroAddress`, `.ZeroAmount`, `.InsufficientBalance`) | **Equivalent** |
| 21 | `FeeExceedsMaximum()` revert | Self-explanatory | **N/A** — no fee | **By design** |
| 22 | `MorphoProxy_AddressNotFound()` revert from `validateData` binary search | Self-explanatory | **N/A** | **By design (low value)** |
| 23 | `AccessControl` roles: `DEFAULT_ADMIN_ROLE`, `WHITELISTER_ROLE`, `FEE_MANAGER_ROLE`, `PAUSER_ROLE` | OpenZeppelin AccessControl with separate role admins | **N/A** — the user's Safe owner *is* the admin of every module on their Safe. No third-party operator has any role. | **Trust-model difference** |
| 24 | Structured events: `Deposit`, `Redeem`, `Reallocate`, `VaultWhitelist`, `VaultRemove`, `FeeUpdate`, `FeeRecipientUpdate`, `Paused`, `Unpaused`, plus `RoleGranted` / `RoleRevoked` from AccessControl | Indexed `user` / `vault` / `from` / `to` parameters | We emit `DepositExecuted(caller, requested, actual)` / `WithdrawalExecuted(caller, requested, actual)` per module, plus per-module bespoke events (`MapleRedeemRequested`, `StEthStakeExecuted`, etc.). Module-add/remove is observable via Safe's `EnabledModule` / `DisabledModule`. | **Equivalent shape, different schema** |
| 25 | Ground-truth measurement via internal counters | None — Rosetta returns the vault's `shares` return value | Our modules measure via `balanceOf(asset, safe)` *delta* before/after, NOT the protocol's return value. Catches Comet's `void` returns and any rounding inconsistencies. | **Stricter** |
| 26 | Recipient pinned in calldata (`onBehalfOf` / `to` / `receiver`) | Yes, via `msg.sender` (which is the smart account) | Yes, via the `safe` immutable in `_buildInnerCall`. | **Equivalent — different mechanism** |

---

## Constraints we genuinely lack (proper gaps to consider closing)

Three constraints stand out as defensive features that *we could and arguably should* add to our modules, independent of any other Rosetta-vs-this-repo decision.

### Gap A. `nonReentrant` on every module entry function

**Rosetta**: `ReentrancyGuard` from OpenZeppelin, applied to `deposit`, `redeem`, `reallocate`.

**Us**: not present in any module.

**Why it matters**: when the Safe drives a protocol call, the protocol can in principle call back into the Safe (via a fallback handler or by triggering an ERC-777-style hook). In our case the Safe doesn't have a fallback handler installed by default and our modules don't have callable surface other than their single entry point, but composing modules across protocols opens the door to re-entry where module A is mid-call into protocol X which itself calls protocol Y for which the same Safe has module B enabled — module B's entry function gates on `_checkAuthorized()` only, not on a re-entry lock.

**Easy fix**: add a `nonReentrant` modifier to every external entry on `BaseDepositModule`, `BaseWithdrawalModule`, and the bespoke (Maple / Lido / Ethena) modules. Cost: one extra SSTORE per call (`~5k gas`). No callsite change. Suggested as an additive PR — should not block release but should land before mainnet.

### Gap B. Same-block reallocation guard

**Rosetta**: `lastDepositTimestamp[asset][user] == block.timestamp` reverts on `deposit` and `reallocate`.

**Us**: not present.

**Why Rosetta has it**: it neutralises a class of single-block flash-loan sandwich attacks against the AMM-priced share computation of an underlying vault, AND it constrains the bot from rebalancing the same position twice per block (rate-limit against runaway fee extraction in a misbehaving solver).

**Why it matters less for us**: 
1. We don't charge a routing fee, so there is no fee-extraction vector to rate-limit.
2. We don't have a `reallocate` instruction at all — rebalances are two separate module calls (`withdraw` from old + `deposit` to new). To execute both in the same block, the bot would have to bundle them into one outer transaction, which is fine if both pass their internal checks.
3. MetaMorpho and most other ERC-4626 vaults we route into have their own sandwich/flash-loan defences at the markets layer.

**When it would matter**: if we ever add a `reallocate`-style atomic-rebalance module (single tx redeem + deposit), we should add the guard at that point. Until then, optional defence-in-depth — would catch a misconfigured solver but isn't load-bearing.

### Gap C. Constructor-time vault.asset() sanity check

**Rosetta**: `_whitelistVault` reverts with `AssetMismatch()` if `IERC4626(vault).asset() != asset`.

**Us**: not present in `Erc4626DepositModule` / `Erc4626WithdrawalModule` constructor. A bad deployment with mismatched `(vault, asset)` will not fail at construction — it will fail at the first `deposit()` call, deep in the trace, with a less obvious error.

**Easy fix**: add the check to the `Erc4626DepositModule` / `Erc4626WithdrawalModule` constructors. Cost: one external view call at deploy. Saves a class of deployment bug.

For Aave V3 / Sparklend / Compound V3 / Maple / Lido / Ethena modules an analogous "is `asset` actually the underlying of this `target`?" check exists naturally in the constructor of each (the Aave Pool / Comet / Maple Pool exposes the underlying token via a view). We currently do none of these.

---

## Constraints that are NOT applicable by design

These are listed for completeness so a reader doesn't mistakenly try to "close the gap" for them.

| # | Constraint | Why it doesn't apply |
|---|---|---|
| 5 / 6 / 7 / 8 / 21 | Routing fee + MAX_FEE cap + fee admin operations | Auto-Rebalancer's fee model is **off-chain** (Rosetta's is also primarily off-chain — the on-chain 0.0001 % is a fraction of the total billing). We have no on-chain billing surface; the bot operator collects fees off-chain. |
| 9 / 10 | Global pause | A global pause is meaningful when one operator runs a shared singleton. Our model has no operator — each user controls their own modules. The user-side analog is `disableModule(addr)`, which neutralises one module instantly without affecting any other user. |
| 18 | `batchWhitelistVaults` / batch removal | We deploy one module per route; no batching is needed because each `enableModule` IS the whitelist entry. |
| 19 | `SameVaultReallocation` | We don't expose a `reallocate` instruction. A rebalance is `module.withdraw()` followed by a different `module.deposit()` — they target different vaults by construction. |
| 22 | `validateData` sorted-list proof | The `validateData` mechanism is a gas-efficient way for the **off-chain solver** to prove that the destination vault is in the canonical solver-considered list. Useful for routing receipts in a multi-tenant proxy. Not needed when each module is bound to a single vault at deployment — the proof is the module's existence. |
| 23 | `AccessControl` with multiple admin roles | The user's Safe owner *is* the only admin on their modules. There are no operator-level / governance-level roles to split. (If your deployment needs that, switch to the Roles-as-policy pattern documented in [`../../rosetta/Compare-P2P-modules-with-Rosetta.md`](../../rosetta/Compare-P2P-modules-with-Rosetta.md).) |

---

## The "max 20 % per protocol" question

This is **not** a `MorphoProxy` constraint. Rosetta does not enforce
allocation caps on-chain at all. The on-chain proxy answers a binary
question per call ("is this `(asset, vault)` pair allow-listed?"); the
quantitative "no more than N % of my portfolio in any one protocol" rule
is enforced by the **off-chain routing engine** when it generates the
deposit / rebalance signal.

The same is true for our repo: a "max X % per protocol" policy would be
the **bot's responsibility**, not the Safe modules'. Per-protocol caps
are economic policy, not security policy — they belong with whoever
decides which UserOp / Safe tx to actually submit.

If you wanted to make caps on-chain-enforceable in our architecture, the
cleanest way would be a separate `AllocationLimitGuard` Safe Guard (note:
not a module — a SafeTxGuard) that pre-checks every deposit module's
output value against a configured limit. This is feasible but out of
scope for the initial module suite.

A close analog exists in Rosetta's stack as well: their **Indexer** /
**Circular** layer is the off-chain home of those constraints, not the
`MorphoProxy`.

---

## Summary

| Category | Count | Status |
|---|---|---|
| Equivalents (different mechanism, same effect) | 9 | ✅ |
| By-design omissions (fee model, batch ops, global pause, etc.) | 11 | ✅ correct |
| Genuine gaps worth closing | 3 | ⚠️ see Gap A / B / C |
| **Total enumerated constraints** | **26** | — |

**To-do (next PR after release)**:

1. Add `nonReentrant` to every module entry function (`BaseRebalancerModule`-level helper or per-module modifier).
2. Add a constructor-time `IERC4626(vault).asset() == asset` (or protocol-specific equivalent) sanity check to every module that deploys against an ERC-4626 / Aave Pool / Comet / Maple Pool / Lido / Ethena target.
3. If a future `reallocate`-style atomic-rebalance module is added, port the same-block guard from `MorphoProxy`.

Everything else in `MorphoProxy` is either already covered by our pattern
in a different mechanism, or correctly absent because our threat model
doesn't include the multi-tenant proxy operator role that those checks
were designed to constrain.
