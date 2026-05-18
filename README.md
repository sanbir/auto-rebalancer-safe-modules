# auto-rebalancer-safe-modules

Custom Safe v1.5.0 modules that let an off-chain Auto-Rebalancer bot **deposit**
and **withdraw** an end user's funds across a fixed allow-list of yield protocols
**without ever taking custody**. Each module is bound at construction to one
`(Safe, protocol target, asset, rebalancerBot)` tuple and exposes exactly one
external function (`deposit` / `withdraw` / `requestRedeem` / `cooldown` /
`unstake` / `requestWithdrawal` …) with all recipients pinned to the Safe in
calldata.

This is the **end-user-Safe sibling** of
[`defi-withdrawal-safe-modules`](../defi-withdrawal-safe-modules/), which
covers the joint curator Safe (P2P + Edge) controlling a Mellow Subvault.
Both repos share the same defensive philosophy; this one provides
**deposits + withdrawals** with the Safe as the direct fund holder.

The architecture decision is recorded in [`docs/ADR.md`](docs/ADR.md).
The route table and per-protocol mapping live in
[`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md).

---

## Supported routes (Ethereum mainnet)

| Protocol | Asset(s) | Deposit module | Withdrawal module(s) |
|---|---|---|---|
| Aave V3 | USDC, USDT | `AaveV3DepositModule` | `AaveV3WithdrawalModule` |
| Sparklend | USDS, USDT | `SparklendDepositModule` | `SparklendWithdrawalModule` |
| Compound V3 | USDC, USDT | `CompoundV3DepositModule` | `CompoundV3WithdrawalModule` |
| Sky Savings USDS | USDS | `SkySavingsUsdsDepositModule` | `SkySavingsUsdsWithdrawalModule` |
| Sky DSR (sDAI) | DAI | `SkyDsrDepositModule` | `SkyDsrWithdrawalModule` |
| Spark Savings (sUSDC) | USDC | `SparkSavingsDepositModule` | `SparkSavingsWithdrawalModule` |
| Fluid Lend | USDC, USDT | `FluidLendDepositModule` | `FluidLendWithdrawalModule` |
| MetaMorpho (Steakhouse, Gauntlet) | USDC, USDT | `MorphoVaultDepositModule` | `MorphoVaultWithdrawalModule` |
| Maple syrupUSDC / syrupUSDT | USDC, USDT | `MapleDepositModule` | `MapleRequestRedeemModule` + `MapleRedeemModule` |
| Lido stETH | ETH ↔ stETH | `LidoStEthDepositModule` | `LidoStEthWithdrawalRequestModule` |
| Ethena sUSDe | USDe | `EthenaSUSDeDepositModule` | `EthenaSUSDeCooldownModule` + `EthenaSUSDeUnstakeModule` |

---

## Architecture in one diagram

```
┌────────────────┐                                        ┌───────────────────────┐
│ Owner EOA      │   1. owner-signs Safe tx to            │ Auto-Rebalancer Bot   │
│ (end user)     │      enableModule(<protocol-module>)   │ (off-chain key)       │
└────────┬───────┘                                        └───────────┬───────────┘
         │                                                            │
         │ owns                                                       │ msg.sender == rebalancerBot
         ▼                                                            │
┌──────────────────────────────────────────────────────────┐          │
│  User's Safe (1-of-1 or n-of-m, end-user-controlled)     │ ◀────────┘
│  - Holds USDC / USDT / DAI / USDS / stETH / sUSDe / aToken / vault shares
│  - Owns withdrawal NFTs (Lido)
│  - Holds Maple share escrow queue position
└────────────────────────────────┬─────────────────────────┘
                                 │
                                 │ execTransactionFromModule (operation = Call, value = 0)
                                 ▼
┌──────────────────────────────────────────────────────────┐
│  Protocol contracts (live mainnet — Aave Pool, Comet,    │
│  ERC-4626 vault, Maple Pool, Lido stETH / WithdrawalQueue,│
│  Ethena sUSDe)                                            │
│                                                           │
│  Every call: recipient parameter pinned to the Safe.      │
└──────────────────────────────────────────────────────────┘
```

---

## Common module guarantees

Every module — regardless of protocol shape — enforces these on-chain invariants:

| Property | Value |
|---|---|
| operation | `Call` (no DelegateCall) |
| value | `0` for ERC-20 paths; explicit ETH for Lido stake |
| target | the immutable protocol contract (`target`) or the immutable asset ERC-20 |
| recipient (`onBehalfOf` / `to` / `dst` / `receiver` / `owner`) | pinned to the Safe in calldata |
| asset | immutable per module |
| amount measurement | `asset.balanceOf(safe)` delta — ground truth |
| ERC-20 allowance hygiene | reset → set → call → reset (USDT-safe) for deposit modules |
| caller authorisation | `msg.sender == rebalancerBot` (immutable) OR live `isOwner(msg.sender)` on the Safe |
| Safe owner/threshold/module/guard/fallback writes | unreachable from the module |

A bug in any single module is `disableModule(addr)` away from being neutralised
and cannot cascade to other modules.

---

## Tests

Each route has a fork test against the live mainnet contract. Full suite uses
no mocks — every protocol call hits real bytecode on the Ethereum mainnet
fork at block `25025000`.

```bash
# .env (NOT committed) — see .env.example for layout
export MAINNET_RPC_URL=https://mainnet.infura.io/v3/<your-infura-id>
export ETHERSCAN_API_KEY=<your-etherscan-api-key>

forge test                                      # full suite
forge test --mt test_FullFlow_AaveV3Usdc -vvvvv # single route, full trace
```

### Per-test scenarios

Each `test_FullFlow_*`:

1. Forks Ethereum mainnet at `FORK_BLOCK = 25025000`.
2. Deploys a 1-of-1 Safe v1.5.0 with `OWNER` as the sole signer
   (via a locally-instantiated `SafeProxyFactory` against the canonical
   mainnet singleton `0x41675C099F32341bf84BFc5382aF534df5C7461a`).
3. Deploys the protocol-specific deposit + withdrawal modules with
   `rebalancerBot = REBALANCER_BOT` (a *non-owner* test address).
4. Enables both modules on the Safe via OWNER-signed `enableModule(...)` tx.
5. Seeds the Safe with the underlying asset using
   `deal(asset, address(safe), amount, true)`.
6. **`REBALANCER_BOT` invokes `module.deposit(amount)`** — asserts
   `balanceOf(asset, safe)` drops, protocol-side receipt token rises.
7. **`REBALANCER_BOT` invokes `module.withdraw(...)`** (or the appropriate
   protocol-specific sequence) — asserts the asset returns to the Safe.

### Notable per-protocol test specifics

| Protocol | Special handling |
|---|---|
| Aave V3, Sparklend | Standard supply/withdraw against the live Pool |
| Compound V3 | Comet has no return value on `supplyTo` / `withdrawTo`; balance-delta measurement is the only ground truth |
| Sky / Spark Savings / Fluid / Morpho | Plain ERC-4626 — the same `Erc4626*Module` underlies all four |
| Maple | Permissions impersonated: `vm.prank(PERMISSIONS_ADMIN)` calls `PoolPermissionManager.setLenderBitmaps(safe, 0x10)`. Pool delegate impersonated to set the Safe to MANUAL withdrawal mode and to `processRedemptions` after the request. Full deposit → requestRedeem → process → redeem cycle covered. |
| Lido | `vm.deal(safe, 10 ether)` then stake; withdrawal-request mints NFT to Safe. Claim is out of scope (multi-day Lido oracle finalisation). |
| Ethena | Full lifecycle: USDe → sUSDe → `cooldownShares` → `vm.warp(cooldownDuration + 1)` → `unstake` → USDe back to Safe. |

---

## Module catalog

```
src/
├── base/
│   ├── BaseRebalancerModule.sol            (abstract)
│   ├── BaseDepositModule.sol               (abstract — approve→supply→re-zero)
│   ├── BaseWithdrawalModule.sol            (abstract — single-call redeem/withdraw)
│   ├── Erc4626DepositModule.sol            (concrete — IERC4626.deposit(amount, safe))
│   └── Erc4626WithdrawalModule.sol         (concrete — IERC4626.redeem(shares, safe, safe))
├── interfaces/
│   ├── IERC20Min.sol
│   ├── IERC4626Min.sol
│   ├── IAaveV3Pool.sol
│   ├── IComet.sol
│   ├── IMaplePool.sol
│   ├── ILido.sol                           (IStETH + ILidoWithdrawalQueue)
│   └── IEthena.sol                         (IStakedUSDe)
├── aave-v3/
│   ├── AaveV3DepositModule.sol             (Pool.supply(asset, amount, safe, 0))
│   └── AaveV3WithdrawalModule.sol          (Pool.withdraw(asset, amount, safe))
├── sparklend/
│   ├── SparklendDepositModule.sol          (extends AaveV3DepositModule)
│   └── SparklendWithdrawalModule.sol       (extends AaveV3WithdrawalModule)
├── compound-v3/
│   ├── CompoundV3DepositModule.sol         (Comet.supplyTo(safe, asset, amount))
│   └── CompoundV3WithdrawalModule.sol      (Comet.withdrawTo(safe, asset, amount))
├── sky/
│   ├── SkySavingsUsdsDepositModule.sol     (sUSDS)
│   ├── SkySavingsUsdsWithdrawalModule.sol
│   ├── SkyDsrDepositModule.sol             (sDAI)
│   └── SkyDsrWithdrawalModule.sol
├── spark/
│   ├── SparkSavingsDepositModule.sol       (sUSDC)
│   └── SparkSavingsWithdrawalModule.sol
├── fluid/
│   ├── FluidLendDepositModule.sol          (fUSDC / fUSDT)
│   └── FluidLendWithdrawalModule.sol
├── morpho/
│   ├── MorphoVaultDepositModule.sol        (Steakhouse / Gauntlet)
│   └── MorphoVaultWithdrawalModule.sol
├── maple/
│   ├── MapleDepositModule.sol              (plain 4626 deposit)
│   ├── MapleRequestRedeemModule.sol        (pool.requestRedeem(shares, safe))
│   └── MapleRedeemModule.sol               (pool.redeem(shares, safe, safe) after queue processing)
├── lido/
│   ├── LidoStEthDepositModule.sol          (stETH.submit{value: amount}(0))
│   └── LidoStEthWithdrawalRequestModule.sol(queue.requestWithdrawals([amount], safe))
└── ethena/
    ├── EthenaSUSDeDepositModule.sol        (plain 4626 USDe → sUSDe)
    ├── EthenaSUSDeCooldownModule.sol       (sUSDe.cooldownShares)
    └── EthenaSUSDeUnstakeModule.sol        (sUSDe.unstake(safe) post-cooldown)
```

---

## Layout

```
auto-rebalancer-safe-modules/
├── src/                      → modules + interfaces, organised per protocol
├── test/                     → fork tests, organised per protocol
├── docs/
│   ├── ADR.md                → custom-modules-vs-Roles decision (this product)
│   └── IMPLEMENTATION_PLAN.md
├── test_logs/                → -vvvvv inspection output, one file per protocol
├── foundry.toml
├── remappings.txt
├── .env.example              → MAINNET_RPC_URL + ETHERSCAN_API_KEY template (NEVER commit real values)
├── .gitignore
└── lib/                      → forge-std, openzeppelin-contracts v5.4.0,
                                 safe-smart-account v1.5.0 (git submodules)
```

## Comparison with sister repo

The two repos implement the same defensive philosophy in different threat
models. Pick:

| If your Safe is … | Use |
|---|---|
| A joint curator Safe controlling a Mellow Subvault, 2-of-2 deposits required, 1-of-2 emergency withdrawals | [`defi-withdrawal-safe-modules`](../defi-withdrawal-safe-modules/) (withdrawal modules only) |
| An end-user Safe holding funds directly, an off-chain Auto-Rebalancer bot needs scoped deposit + withdraw authority | **this repo** |

## License

MIT. See SPDX headers in each source file.
