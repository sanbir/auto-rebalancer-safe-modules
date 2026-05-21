# ADR-0002: Add per-protocol singleton Proxies (v2 topology)

**Status**: Accepted
**Date**: 2026-05-12 (supersedes the v1 portion of [ADR-0001](ADR.md) on execution layer)
**Deciders**: P2P engineering (Auto-Rebalancer track)
**Scope**: Introduces a singleton per-protocol Proxy layer between the user
Safe and the underlying yield protocol. Refactors every Safe module to a thin
forwarder pinned to one `(Safe, Proxy, target, asset, rebalancerBot)` tuple.
Retains v1's threat-model invariants (recipient pinning, allowance hygiene,
`disableModule` blast radius) while adding the constraints Rosetta's
`MorphoProxy` enforces (`Pausable`, `ReentrancyGuard`, same-block guard,
routing-fee on `reallocate`, asset-target whitelist with allowance revocation
on remove, role-separated access control).

---

## Context

[ADR-0001](ADR.md) chose **per-protocol custom Safe modules calling the
underlying protocol directly** (2-tier: Safe → Protocol). Each module was
bound at construction to a single route and carried all the safety
invariants inline.

The follow-up audit pass against Rosetta's deployed `MorphoProxy`
(`onchain-source/00_unknown_0.sol`) — recorded in
[`Rosetta-MorphoProxy-On-chain-constraints.md`](Rosetta-MorphoProxy-On-chain-constraints.md) —
found three implementation gaps in our v1 (Gap A `nonReentrant`, Gap B
same-block guard, Gap C constructor-time asset/target sanity) and one
**topological** gap: our v1 had no global pause, no operator-curated
whitelist, no routing-fee mechanism, no admin-bounded fee cap. The
defense-in-depth multiplier Rosetta gets from its proxy-tier was simply
absent.

The product team also wanted explicit on-chain routing-fee collection
(matching Rosetta's `0.0001 %` on `reallocate`) so that the bot operator
can bill rebalances on-chain instead of relying exclusively on off-chain
invoices.

This ADR adopts Rosetta's 3-tier topology while keeping v1's per-Safe
module pattern as the per-user authorisation layer (since we use Safe, not
ERC-4337 smart accounts).

---

## Decision

> **Introduce per-protocol singleton Proxy contracts between every Safe and
> every protocol target. Refactor every Safe module to a thin forwarder
> that authenticates the bot and drives the Safe to call the Proxy. Apply
> all Rosetta-style invariants — pause, reentrancy, same-block, fee,
> whitelist, role separation — at the Proxy layer.**

### Topology

```
        ┌── Owner EOA ──────────────────────────────────────┐
        │ signs once per protocol to enable a Safe module   │
        ▼                                                   │
┌───────────────────────────────┐                           │
│ User's Safe v1.5 (1-of-N)     │                           │
│ - Holds funds + receipt tokens│                           │
│ - Per-protocol-direction      │                           │
│   modules enabled (1-of-2,    │                           │
│   1-of-3 per protocol family) │                           │
└────────┬──────────────────────┘                           │
         │ execTransactionFromModule(proxy, 0, calldata)    │
         ▼                                                  │
┌───────────────────────────────┐                           │
│ Singleton per-protocol Proxy  │ ◀── PROXY_ADMIN curates ──┘
│ (admin-managed, shared        │     whitelist + fee + pause
│  across all users)            │
│                               │
│  Invariants enforced here:    │
│   - assetTargetWhitelist      │
│   - whenNotPaused             │
│   - nonReentrant              │
│   - same-block guard          │
│   - routing fee (on reallocate)│
│   - asset/target binding check│
└────────┬──────────────────────┘
         │ direct protocol call
         ▼
┌──────────────────────────────────────────┐
│ Aave V3 Pool, Comet, MetaMorpho vault,   │
│ Maple Pool + WithdrawalManagerQueue,     │
│ stETH + WithdrawalQueueERC721            │
└──────────────────────────────────────────┘
```

### Singleton Proxies (admin-managed, shared by all users)

| Proxy | Protocols covered | Operations | Why |
|---|---|---|---|
| `AaveV3Proxy` | Aave V3, Sparklend | deposit, withdraw (via aToken pull) | identical ABI between Aave V3 and Sparklend; one proxy, multiple Pool addresses whitelisted |
| `CompoundV3Proxy` | Compound V3 Comets | deposit (`supplyTo`), withdraw (`Comet.allow` + `withdrawFrom`) | comet markets expose explicit on-behalf-of patterns |
| `Erc4626Proxy` | Sky, Spark Savings, Fluid, MetaMorpho, Maple deposit, Ethena deposit | deposit, redeem, **reallocate** (the only fee-charging op) | every ERC-4626 vault is the same ABI |
| `MapleRedemptionProxy` | Maple syrupUSDC, syrupUSDT | `requestRedeem`, `removeShares`, `redeem` after queue processing | Maple's FIFO queue requires a stable address to hold queue state; the proxy is that address, processed in MANUAL mode by the pool delegate |
| `LidoStEthWithdrawalProxy` | Lido stETH withdrawal | `requestWithdrawal` | Lido WithdrawalQueueERC721 accepts on-behalf-of with stETH allowance |

### Direct-from-Safe (no proxy by deliberate design)

Two paths stay direct because proxying them would either commingle per-Safe
protocol-side state or add steps with zero security benefit:

- **Lido stake**: `stETH.submit{value: amount}(0)` mints stETH to
  `msg.sender`. Proxying requires the proxy to receive stETH and forward
  it to the Safe — pointless extra step.
- **Ethena cooldown/unstake**: `sUSDe.cooldowns[]` is keyed by
  `msg.sender` and stores a *single* underlying-amount per address. A
  singleton proxy would commingle every Safe's cooldown into one state
  slot, breaking the protocol invariant. Cooldown and unstake therefore
  run as direct Safe-driven calls to sUSDe.

These exceptions are documented in the relevant module headers
(`LidoStEthDepositModule`, `EthenaSUSDeCooldownModule`,
`EthenaSUSDeUnstakeModule`).

### Thin Safe modules (per-Safe, per-protocol-direction)

Each Safe module is now ~20-40 LOC and exposes one external function.
Construction binds `(safe, proxy, target, asset, rebalancerBot)`. The
module:

1. Authenticates the caller (`rebalancerBot` immutable OR live `isOwner`).
2. Sets allowance: `approve(proxy, 0)` then `approve(proxy, amount)` —
   USDT-safe.
3. Drives the Safe to call `Proxy.deposit/withdraw/redeem/reallocate(...)`.
4. Re-zeros the allowance at the end.
5. Carries a `nonReentrant` modifier private to itself (defence in depth;
   the Proxy also has OZ `ReentrancyGuard`).

The Proxy's `deposit`/`withdraw` enforces the whitelist + pause +
same-block + reentrancy guards, then makes the protocol call with the
recipient pinned to `msg.sender` (the Safe).

### Routing fee (matching Rosetta's MorphoProxy economic model)

- Default `fee = 1e12` (0.0001 % in WAD).
- Hard cap `MAX_FEE = 1e15` (0.1 %), immutable.
- Charged **only on `Erc4626Proxy.reallocate`** — atomic redeem +
  optional top-up + deposit into a second whitelisted vault.
- Deposits and standalone withdrawals pay no fee.
- `FEE_MANAGER_ROLE` can change `feeRecipient`; only `DEFAULT_ADMIN_ROLE`
  can change `fee` (within `[0, MAX_FEE]`).

### Role separation (AccessControl)

| Role | Powers |
|---|---|
| `DEFAULT_ADMIN_ROLE` | grant/revoke other roles, `setFee` |
| `WHITELISTER_ROLE` | `whitelistTarget`, `removeTarget`, batch variants |
| `FEE_MANAGER_ROLE` | `setFeeRecipient` |
| `PAUSER_ROLE` | `pause`, `unpause` |

In the test deployments all four roles are held by `PROXY_ADMIN` for
brevity; production should split across distinct multisigs.

---

## Consequences

### Positive

- **All three v1 gaps closed**: `nonReentrant` (module + proxy double),
  same-block guard (proxy), asset/target binding check (proxy
  `_verifyAssetTargetBinding` at whitelist time).
- **Routing fee on-chain**: the bot operator earns ~0.0001 % of routed
  volume per `reallocate` without an off-chain billing pipeline.
- **Global kill switch**: `PAUSER_ROLE.pause()` halts every user's flow
  on a given protocol instantly. v1 required disabling each user's
  module separately.
- **Curated whitelist**: a new MetaMorpho vault is added by one admin
  `whitelistTarget(USDC, gtUSDC)` call against the Erc4626Proxy. v1
  required redeploying + auditing + enabling a new module per user.
- **Defense in depth**: every action now passes two policy layers —
  the module (Solidity-pinned recipient + allowance hygiene) and the
  proxy (whitelist + pause + same-block + reentrancy + asset binding).
  Either layer alone catches the bug class.
- **Per-protocol blast radius preserved**: a bug in `Erc4626Proxy` cannot
  affect `AaveV3Proxy` or `CompoundV3Proxy`; pause flips at the proxy
  level. A bug in a Safe module is still `disableModule(addr)` away
  from neutralisation.

### Negative

- **Two-step trust delegation**: the user now trusts (a) their Safe
  module's correctness AND (b) the singleton proxy's admin curation
  hygiene. v1 had only (a). The proxy admin is now a third-party trusted
  curator (analogous to MetaMorpho's curator role) — but with strictly
  bounded power: cannot move funds, cannot bypass module auth, cannot
  bypass `Pausable`/`ReentrancyGuard`. Worst case is a malicious admin
  whitelisting a fake vault, which is the same risk MetaMorpho LPs
  already accept by entering a curator's vault.
- **Compilation requires `via_ir`**: the AaveV3 Pool's
  `getReserveData(asset)` returns a 15-element tuple that overflows the
  EVM stack in regular Yul. `foundry.toml` now sets `via_ir = true`. Build
  time is ~12 s vs ~1 s in v1.
- **More test surface**: the test suite must deploy + role-grant +
  whitelist the proxy in every test setup. The v2 `BaseFork.t.sol`
  helpers absorb this complexity.

### Neutral / requires discipline

- **Proxy admin governance**: production deployment will assign the four
  roles to distinct multisigs (or a single multisig with strict change
  control). A `modules.json` plus a `proxies.json` deployment manifest
  enumerating every enabled module + every proxy whitelist entry should
  be kept in repo.
- **Same-block guard implications**: a bot doing
  `withdraw(Aave) → deposit(Morpho)` in the same block now succeeds (the
  guard is per-`(asset, user)` on the **same** proxy, not across
  proxies). A bot doing `deposit + reallocate` on the same Erc4626Proxy
  in the same block reverts — by design, but tests must `vm.roll +
  vm.warp` between them.

---

## Mandatory invariants (v2)

| Invariant | Layer | Mechanism |
|---|---|---|
| `operation = Call` | Module | Hard-coded in `_drive` |
| `value = 0` (except Lido stake) | Module | Hard-coded |
| recipient/owner pinned to Safe | Both | Module passes Safe in calldata; Proxy uses `msg.sender` from the Safe call |
| asset/target binding | Proxy | `_verifyAssetTargetBinding` at whitelist time |
| pause kill switch | Proxy | `whenNotPaused` on every entry |
| reentrancy guard | Both | OZ `ReentrancyGuard` on Proxy; private guard on Module |
| same-block guard | Proxy | `lastActionTimestamp[asset][user]` |
| routing fee | Proxy | only on `Erc4626Proxy.reallocate`, capped by `MAX_FEE = 0.1 %` |
| allowance hygiene | Module | `approve(0) → approve(amount) → call → approve(0)` |
| allowance revocation on delisting | Proxy | `_removeTarget` calls `IERC20(asset).forceApprove(target, 0)` |
| caller authorisation | Module | `rebalancerBot` immutable OR live `isOwner(safe, msg.sender)` |
| Safe management writes unreachable | Module | only target/asset/proxy can be called by the module |

---

## Test coverage (v2)

All 28 tests pass on mainnet fork at `FORK_BLOCK = 25025000` with no
mocks:

| Suite | Tests | Highlights |
|---|---|---|
| AaveV3 | 10 | Full flow (USDC, USDT), owner manual fallback, unauthorised revert, zero-amount revert, not-whitelisted revert, paused revert, admin role gate, fee cap, fee recipient update, removeTarget allowance revocation |
| Sparklend | 2 | USDS, USDT full flow against the live Sparklend Pool |
| Compound V3 | 2 | cUSDCv3, cUSDTv3 — first call triggers `Comet.allow(proxy, true)` then `withdrawFrom` |
| Sky | 2 | sUSDS, sDAI |
| Spark Savings | 1 | sUSDC |
| Fluid | 2 | fUSDC, fUSDT |
| MetaMorpho | 5 | Steakhouse USDC/USDT, Gauntlet USDC Prime/Core, **reallocate(Steak→Gauntlet) charges 0.0001 % fee — 100 000 wei on 100 k USDC verified** |
| Maple | 1 | syrupUSDC full request → process → redeem cycle via MapleRedemptionProxy in MANUAL mode |
| Lido | 2 | stake (direct), withdrawal request via LidoStEthWithdrawalProxy |
| Ethena | 1 | deposit via Erc4626Proxy + cooldown + warp + unstake (cooldown/unstake stay direct from Safe) |

Saved transcripts under [`test_logs/`](../test_logs/) with `_v2.txt`
suffix.

---

## Alternatives considered

### A. Keep v1 (direct-from-Safe modules only)

**Why rejected**: misses every per-proxy invariant from Rosetta's
MorphoProxy (pause, fee, curated whitelist, same-block guard). Per-user
module redeploy + audit per new venue is too slow. Cannot collect
routing fees on-chain.

### B. Use Rosetta's actual deployed MorphoProxy directly

See [`v2-vs-rosetta.md`](v2-vs-rosetta.md). Possible in principle on
HyperEVM (where Rosetta's MorphoProxy is deployed) but not on mainnet
(no Rosetta proxy exists there).

### C. Singleton router module per Safe, calling many proxies

Possible but loses per-route disable granularity. The current pattern —
one thin Safe module per (protocol, direction) — keeps `disableModule`
as a precise tool. We will migrate to this option per the anti-sprawl
rule from [ADR-0001](ADR.md#anti-sprawl-rule) once enabled-module count
on a single Safe grows past ~20.

---

## References

- [`Rosetta-MorphoProxy-On-chain-constraints.md`](Rosetta-MorphoProxy-On-chain-constraints.md) — the gap analysis that triggered this ADR.
- [`auto-rebalancer-safe-modules-vs-rosetta.md`](auto-rebalancer-safe-modules-vs-rosetta.md) — v1 vs Rosetta.
- [`../../rosetta/onchain-source/00_unknown_0.sol`](../../rosetta/onchain-source/00_unknown_0.sol) — Rosetta MorphoProxy source.
- [`v2-vs-rosetta.md`](v2-vs-rosetta.md) — v2 architectural comparison + the "could we use Rosetta's actual MorphoProxy?" question.
