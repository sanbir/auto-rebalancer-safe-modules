# Implementation Plan (v2 — 3-tier proxy topology)

> v1 plan archived in git history. v2 introduces per-protocol singleton
> Proxies between Safe and protocol. See
> [`ADR-0002-v2-proxy-topology.md`](ADR-0002-v2-proxy-topology.md).

## Goal

Mirror Rosetta's `MorphoProxy` defensive primitives — `Pausable`,
`ReentrancyGuard`, same-block guard, asset-target whitelist, role
separation, `0.0001 %` routing fee on `reallocate` — applied on a
singleton per-protocol proxy that every user's Safe forwards to via a
thin per-(Safe, Proxy) Safe module.

## Constraints

- **No mocks.** Tests fork mainnet at `FORK_BLOCK = 25025000`.
- **Real protocol contracts** at their canonical mainnet addresses.
- **`MAINNET_RPC_URL` / `ETHERSCAN_API_KEY`** read from env, NEVER committed.
- **`via_ir = true`** required for compilation (Aave V3 Pool's 15-tuple
  return blows the EVM stack in regular Yul).

## Routes table (verified mainnet addresses)

| Route | Per-protocol Proxy | Whitelist entry (asset → target) |
|---|---|---|
| Aave V3 USDC, USDT | `AaveV3Proxy` | `(USDC, AaveV3Pool)`, `(USDT, AaveV3Pool)` |
| Sparklend USDS, USDT | `AaveV3Proxy` (shared) | `(USDS, SparklendPool)`, `(USDT, SparklendPool)` |
| Compound V3 USDC, USDT | `CompoundV3Proxy` | `(USDC, cUSDCv3)`, `(USDT, cUSDTv3)` |
| Sky Savings (sUSDS) | `Erc4626Proxy` | `(USDS, sUSDS)` |
| Sky DSR (sDAI) | `Erc4626Proxy` | `(DAI, sDAI)` |
| Spark Savings (sUSDC) | `Erc4626Proxy` | `(USDC, sUSDC)` |
| Fluid (fUSDC, fUSDT) | `Erc4626Proxy` | `(USDC, fUSDC)`, `(USDT, fUSDT)` |
| MetaMorpho Steakhouse USDC, USDT | `Erc4626Proxy` | `(USDC, steakUSDC)`, `(USDT, steakUSDT)` |
| MetaMorpho Gauntlet USDC Prime, Core | `Erc4626Proxy` | `(USDC, gtUSDC)`, `(USDC, gtUSDCcore)` |
| Maple syrupUSDC (deposit) | `Erc4626Proxy` | `(USDC, syrupUSDC)` |
| Maple syrupUSDC (redeem) | `MapleRedemptionProxy` | `(USDC, syrupUSDC)` |
| Lido stETH (stake) | none — direct call | n/a |
| Lido stETH (withdrawal request) | `LidoStEthWithdrawalProxy` | `(stETH, WithdrawalQueue)` |
| Ethena sUSDe (deposit) | `Erc4626Proxy` | `(USDe, sUSDe)` |
| Ethena sUSDe (cooldown / unstake) | none — direct call | n/a |

(Mainnet addresses listed inline in the test files.)

## Build / test loop

```bash
export $(grep -v '^#' .env | xargs)

forge build
forge test                                              # whole suite
forge test --match-path 'test/morpho/*.t.sol' -vvv     # one suite
forge test --match-test test_Reallocate -vvvvv         # one test, full trace
```

## Status checklist

### Source code (v2)

- [x] `BaseProxy.sol` — roles + pause + reentrancy + same-block + fee + whitelist
- [x] `BaseProxyErrors.sol`, `BaseProxyEvents.sol`
- [x] `AaveV3Proxy.sol` — deposit + withdraw (aToken pull)
- [x] `CompoundV3Proxy.sol` — deposit + withdraw (`allow` + `withdrawFrom`)
- [x] `Erc4626Proxy.sol` — deposit + redeem + reallocate (fee-charging)
- [x] `MapleRedemptionProxy.sol` — request + remove + redeem (queue handling)
- [x] `LidoStEthWithdrawalProxy.sol` — requestWithdrawal
- [x] `BaseRebalancerModule.sol` — auth + execTransactionFromModule helper
- [x] `Erc4626DepositModule.sol`, `Erc4626WithdrawalModule.sol`, `Erc4626ReallocateModule.sol`
- [x] Per-protocol named modules (Aave V3, Sparklend, Compound V3, Sky×2, Spark, Fluid, Morpho, Maple×3, Lido×2, Ethena×3)
- [x] Interfaces unchanged from v1

### Tests (v2)

- [x] `BaseFork.t.sol` shared scaffolding
- [x] AaveV3: 10 tests (full flow + admin paths + negatives)
- [x] Sparklend: 2 tests (USDS, USDT)
- [x] Compound V3: 2 tests (USDC, USDT)
- [x] Sky: 2 tests (sUSDS, sDAI)
- [x] Spark Savings: 1 test (sUSDC)
- [x] Fluid: 2 tests (fUSDC, fUSDT)
- [x] MetaMorpho: 5 tests — incl. **`reallocate` charges 0.0001 % fee verified**
- [x] Maple: 1 test (syrupUSDC full request → process → redeem)
- [x] Lido: 2 tests (stake, withdrawal-request)
- [x] Ethena: 1 test (deposit + cooldown + warp + unstake)

**Total: 28 tests, all passing on fork at block 25 025 000.**

### Documentation

- [x] `IMPLEMENTATION_PLAN.md` (this file)
- [x] `ADR.md` (v1 ADR — module pattern still applies)
- [x] `ADR-0002-v2-proxy-topology.md` (v2 ADR — proxy tier introduction)
- [x] `Rosetta-MorphoProxy-On-chain-constraints.md` (gap analysis driving v2)
- [x] `v2-vs-rosetta.md` (post-v2 comparison + "use Rosetta's actual MorphoProxy" answer)
- [x] `README.md`

## Key v2 design decisions

1. **Per-protocol singleton Proxies.** One Proxy per protocol family
   (Aave V3, Compound V3, ERC-4626, Maple, Lido). All Safes share each
   Proxy. Whitelist + pause + fee + roles live on the Proxy.

2. **Thin Safe modules.** Each module forwards to one Proxy with one
   binding immutable target. Maintains v1's per-protocol-direction
   modularity for blast-radius purposes.

3. **Routing fee on `reallocate` only.** Mirrors Rosetta's MorphoProxy.
   Default `0.0001 %`, capped at `MAX_FEE = 0.1 %` (immutable). Deposits
   and standalone withdrawals charge no fee.

4. **Allowance hygiene at both layers.** Module does
   `approve(0) → approve(amount) → call → approve(0)` on the asset to
   the Proxy. Proxy does `forceApprove` to the underlying protocol then
   `approve(target, 0)` when delisting.

5. **Recipient pinning at both layers.** Module passes `safe` to Proxy;
   Proxy uses `msg.sender` (= Safe) as recipient in the protocol call.
   Double-layer defence.

6. **Direct-from-Safe carve-outs.** Lido stake (`stETH.submit`) and
   Ethena cooldown/unstake stay direct because proxying either adds an
   unnecessary transfer (Lido) or commingles per-user state in a
   singleton (Ethena `cooldowns[msg.sender]`).

7. **Aave withdrawals via aToken pull.** Aave V3 has no on-behalf-of
   withdrawal; `Pool.withdraw` burns from `msg.sender`. The proxy
   pulls aTokens from the Safe (allowance pre-set by the module) and
   then calls `Pool.withdraw` from itself; underlying is sent to the
   Safe.

8. **Compound V3 withdrawals via `allow` + `withdrawFrom`.** First
   withdrawal call ensures the Safe has set `Comet.allow(proxy, true)`
   once; subsequent calls use `withdrawFrom(Safe, Safe, asset, amount)`.

9. **Maple withdrawals via MANUAL mode.** `MapleRedemptionProxy.requestRedeem`
   transfers shares from the Safe into the proxy, which then calls
   `Pool.requestRedeem(shares, address(this))`. The pool delegate
   processes redemptions targeting the proxy (so the proxy must be
   MANUAL-mode-flagged by the delegate). `MapleRedemptionProxy.redeem`
   then calls `Pool.redeem(shares, this, this)` and transfers underlying
   to the Safe.

10. **`via_ir = true` is now required** because Aave V3's
    `getReserveData(asset)` returns a 15-element tuple that exceeds the
    stack-depth budget under regular Yul.

## Compilation / runtime notes

- `forge test` against the slow public RPC took a long time on v1
  (~6–13 min per suite). With a private RPC (Alchemy / Infura) each suite
  runs in 5–30 s.
- The reallocate test triggers the same-block guard if the deposit and
  reallocate happen in the same block. Tests now `vm.roll +
  vm.warp` between them.
