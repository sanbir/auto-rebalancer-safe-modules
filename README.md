# auto-rebalancer-safe-modules

Non-custodial Auto-Rebalancer for Safe-using end users. **3-tier topology**:

```text
Owner EOA ── owns ──▶ User's Safe ── execTransactionFromModule ──▶ Singleton Proxy ──▶ Protocol
                       (1-of-N)        (per-Safe thin module          (per-protocol         (Aave, Comet,
                                        forwards bot's calls)          admin-curated)        MetaMorpho, …)
```

Bot routes the user's stablecoins (and ETH/USDe for Lido/Ethena) across yield venues without ever taking custody.
Mirrors Rosetta's `MorphoProxy` defensive primitives — `Pausable`, `ReentrancyGuard`, same-block guard,
asset-target whitelist, role-separated access control, `0.0001 %` routing fee on
`reallocate` (capped at `0.1 %`) — applied on a singleton per-protocol proxy that every user's Safe forwards to.

See [docs/ADR-0002-v2-proxy-topology.md](docs/ADR-0002-v2-proxy-topology.md) for the architecture decision
and [docs/v2-vs-rosetta.md](docs/v2-vs-rosetta.md) for the Rosetta-side comparison.

---

## Supported routes (Ethereum mainnet)

| Protocol | Per-protocol Proxy | Modules (per-Safe) |
|---|---|---|
| Aave V3 | `AaveV3Proxy` | `AaveV3DepositModule`, `AaveV3WithdrawalModule` |
| Sparklend | `AaveV3Proxy` (one Proxy, different Pool address whitelisted) | `SparklendDepositModule`, `SparklendWithdrawalModule` |
| Compound V3 (cUSDCv3, cUSDTv3) | `CompoundV3Proxy` | `CompoundV3DepositModule`, `CompoundV3WithdrawalModule` |
| Sky Savings (sUSDS), Sky DSR (sDAI) | `Erc4626Proxy` | `SkySavingsUsdsDepositModule`+Withdrawal; `SkyDsrDepositModule`+Withdrawal |
| Spark Savings (sUSDC) | `Erc4626Proxy` | `SparkSavingsDepositModule`+Withdrawal |
| Fluid (fUSDC, fUSDT) | `Erc4626Proxy` | `FluidLendDepositModule`+Withdrawal |
| MetaMorpho (Steakhouse, Gauntlet) | `Erc4626Proxy` (+ `Erc4626ReallocateModule` for fee-charging atomic rebalance) | `MorphoVaultDepositModule`+Withdrawal |
| Maple (syrupUSDC, syrupUSDT) | `Erc4626Proxy` (deposit) + `MapleRedemptionProxy` (request+redeem) | `MapleDepositModule`, `MapleRequestRedeemModule`, `MapleRedeemModule` |
| Lido (ETH ↔ stETH) | `LidoStEthWithdrawalProxy` (withdrawal only; stake is direct) | `LidoStEthDepositModule`, `LidoStEthWithdrawalRequestModule` |
| Ethena (sUSDe) | `Erc4626Proxy` (deposit only; cooldown/unstake direct) | `EthenaSUSDeDepositModule`, `EthenaSUSDeCooldownModule`, `EthenaSUSDeUnstakeModule` |

Two protocols intentionally stay direct-from-Safe (no proxy) because the upstream protocol's state
is keyed to `msg.sender` and a singleton proxy would commingle it: **Ethena cooldown / unstake**
(`sUSDe.cooldowns[]` is per-msg.sender) and **Lido stake** (`stETH.submit` mints to msg.sender;
proxying adds an unnecessary transfer step).

---

## On-chain invariants (mirror of Rosetta's MorphoProxy)

| Property | Layer | Mechanism |
|---|---|---|
| `operation = Call` | Module | `_drive` hardcodes `Enum.Operation.Call` |
| `value = 0` (except Lido stake) | Module | hardcoded |
| recipient/owner pinned to Safe | Both | Module passes `safe` in calldata; Proxy uses `msg.sender` (= Safe) as the recipient in the protocol call |
| asset/target binding sanity | Proxy | `_verifyAssetTargetBinding(asset, target)` at whitelist time |
| Pause kill switch | Proxy | `Pausable`, `PAUSER_ROLE.pause()` halts every user's flow per protocol instantly |
| Reentrancy guard | Both | OZ `ReentrancyGuard` on Proxy + private guard on Module |
| Same-block guard | Proxy | `lastActionTimestamp[asset][user]` reverts deposit/reallocate within the same block |
| Routing fee | Proxy | `Erc4626Proxy.reallocate` only — default `0.0001 %`, capped at `MAX_FEE = 0.1 %` (immutable) |
| Allowance hygiene | Module | `approve(0) → approve(amount) → call → approve(0)` (USDT-safe) |
| Allowance revocation on delisting | Proxy | `_removeTarget` calls `IERC20.forceApprove(target, 0)` |
| Caller authorisation | Module | `msg.sender == rebalancerBot` (immutable) OR live `IOwnerManager(safe).isOwner(msg.sender)` |
| Safe management writes unreachable | Module | only `proxy`, `target`, or `asset` immutables can be reached via the module |

Role separation on every proxy: `DEFAULT_ADMIN_ROLE`, `WHITELISTER_ROLE`, `FEE_MANAGER_ROLE`, `PAUSER_ROLE`.

---

## Tests

**28 fork tests, all passing, no mocks**, against Ethereum mainnet at `FORK_BLOCK = 25025000`.

```bash
# Copy .env.example to .env (NOT committed) and fill in:
export MAINNET_RPC_URL=https://mainnet.infura.io/v3/<your-id>
export ETHERSCAN_API_KEY=<your-key>

forge test                                              # whole suite
forge test --match-path 'test/morpho/*.t.sol' -vvv     # one suite
forge test --match-test test_Reallocate -vvvvv         # one test, full trace
```

| Suite | Tests | Notable paths |
|---|---|---|
| AaveV3 | 10 | full flow (USDC, USDT), aToken-pull withdraw, owner manual fallback, unauthorised revert, zero-amount revert, not-whitelisted revert, **paused revert**, **admin role gate**, **fee cap**, **fee recipient update**, **removeTarget allowance revocation** |
| Sparklend | 2 | full flow (USDS, USDT) on live Sparklend Pool via shared AaveV3Proxy |
| Compound V3 | 2 | cUSDCv3, cUSDTv3 — first call triggers `Comet.allow(proxy, true)` then `withdrawFrom` |
| Sky | 2 | sUSDS + sDAI |
| Spark Savings | 1 | sUSDC |
| Fluid | 2 | fUSDC, fUSDT |
| MetaMorpho | 5 | Steakhouse USDC/USDT, Gauntlet USDC Prime/Core, **`reallocate(Steak.USDC → Gauntlet.USDC)` charges 0.0001 % = 100 000 wei on 100 k USDC** |
| Maple | 1 | syrupUSDC full request → process → redeem via MapleRedemptionProxy in MANUAL mode |
| Lido | 2 | stake (direct), withdrawal request via LidoStEthWithdrawalProxy |
| Ethena | 1 | deposit via Erc4626Proxy → cooldown (direct) → warp → unstake (direct) |

Saved per-suite logs under [`test_logs/`](test_logs/) with `_v2.txt` suffix.

### Per-test scenario shape

1. Fork Ethereum mainnet at `FORK_BLOCK = 25025000`.
2. Deploy a 1-of-1 Safe v1.5.0 with `OWNER` as the sole signer.
3. Deploy the relevant singleton Proxies (in production these are
   long-lived; in tests they're per-suite for isolation).
4. As `PROXY_ADMIN`: whitelist the `(asset, target)` pairs the test uses.
5. Deploy thin Safe modules bound to `(Safe, proxy, target, asset, REBALANCER_BOT)`.
6. Owner-signed Safe tx: `enableModule(...)` for each module.
7. Seed the Safe with the asset (`deal(token, safe, amount, true)`).
8. `vm.prank(REBALANCER_BOT)`: invoke each module's entry function in
   sequence; assert on real on-chain receipt-token balances.

---

## Layout

```text
auto-rebalancer-safe-modules/
├── src/
│   ├── interfaces/                       (minimal protocol ABIs)
│   ├── proxies/                          (singletons — admin-managed)
│   │   ├── BaseProxy.sol                 — AccessControl + Pausable + ReentrancyGuard + fee + whitelist
│   │   ├── BaseProxyErrors.sol
│   │   ├── BaseProxyEvents.sol
│   │   ├── AaveV3Proxy.sol               — Aave V3 + Sparklend
│   │   ├── CompoundV3Proxy.sol           — Comet allow + withdrawFrom
│   │   ├── Erc4626Proxy.sol              — deposit + redeem + reallocate (fee-charging)
│   │   ├── MapleRedemptionProxy.sol      — request + redeem with FIFO queue
│   │   └── LidoStEthWithdrawalProxy.sol  — requestWithdrawal
│   ├── base/                             (shared module scaffolding)
│   │   ├── BaseRebalancerModule.sol      — auth + execTransactionFromModule
│   │   ├── Erc4626DepositModule.sol      — generic 4626 deposit forwarder
│   │   ├── Erc4626WithdrawalModule.sol   — generic 4626 redeem forwarder
│   │   └── Erc4626ReallocateModule.sol   — atomic rebalance (the fee-paying op)
│   └── {aave-v3, sparklend, compound-v3, sky, spark, fluid, morpho, maple, lido, ethena}/
│                                          per-protocol named modules
├── test/
│   ├── BaseFork.t.sol                    — shared fork + Safe deployment
│   └── per-protocol/…                    — full E2E tests against live mainnet
├── docs/
│   ├── ADR.md                            — v1 ADR (still applies to module pattern)
│   ├── ADR-0002-v2-proxy-topology.md     — v2: introduce per-protocol Proxies
│   ├── IMPLEMENTATION_PLAN.md            — v2 routes table + status
│   ├── Rosetta-MorphoProxy-On-chain-constraints.md
│   ├── auto-rebalancer-safe-modules-vs-rosetta.md  (v1 vs Rosetta)
│   └── v2-vs-rosetta.md                  (v2 vs Rosetta; includes 'use Rosetta's MorphoProxy?' answer)
├── test_logs/                            — saved -v3 transcripts per suite
├── foundry.toml                          — `via_ir = true` required (Aave 15-tuple stack)
├── remappings.txt
├── .env.example                          — NEVER commit real RPC URL or API key
└── lib/                                  — forge-std, OZ v5.4.0, Safe v1.5.0
```

---

## Comparison with sister repos

| Use case | Pick |
|---|---|
| Joint curator Safe (P2P + Edge 2-of-2) on a Mellow Subvault, 2-of-2 deposit + 1-of-2 emergency withdraw | [`defi-withdrawal-safe-modules`](../defi-withdrawal-safe-modules/) (withdrawal modules only) |
| End-user Safe holding funds directly, off-chain Auto-Rebalancer bot with scoped deposit + withdraw + reallocate authority | **this repo (v2)** |
| ERC-4337 / Privy retail user, paymaster-sponsored gas, single-tap onboarding | Rosetta-style stack (see [`docs/v2-vs-rosetta.md`](docs/v2-vs-rosetta.md)) |

## License

MIT — see SPDX headers.
