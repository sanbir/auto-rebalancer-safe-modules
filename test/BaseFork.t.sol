// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Test, console2} from "forge-std/Test.sol";

import {Safe} from "safe-contracts/Safe.sol";
import {SafeProxy} from "safe-contracts/proxies/SafeProxy.sol";
import {SafeProxyFactory} from "safe-contracts/proxies/SafeProxyFactory.sol";
import {Enum} from "safe-contracts/libraries/Enum.sol";
import {ISafe} from "safe-contracts/interfaces/ISafe.sol";

/// @notice Minimal helpers used across the Auto-Rebalancer fork tests.
interface IERC20Min {
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
    function transfer(address, uint256) external returns (bool);
    function decimals() external view returns (uint8);
    function symbol() external view returns (string memory);
    function totalSupply() external view returns (uint256);
}

interface IWETH9 {
    function deposit() external payable;
    function withdraw(uint256) external;
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
    function transfer(address, uint256) external returns (bool);
}

/// @notice Shared scaffolding for the Auto-Rebalancer fork tests.
///
///         End-user-style Safe: 1-of-1 with `OWNER` as the sole signer. The Safe holds
///         the funds directly (no Mellow Subvault layer). A separate `REBALANCER_BOT`
///         address — NOT a Safe owner — is wired into each module at construction and
///         is what actually invokes module entry points.
///
///         Each per-protocol test:
///           1. Deploys the relevant Auto-Rebalancer deposit + withdrawal modules.
///           2. Enables both modules on the Safe via a single-owner-signed Safe tx.
///           3. Funds the Safe with the underlying asset (`deal` or live ETH).
///           4. Calls `module.deposit(amount)` as the `rebalancerBot` and asserts on
///              real protocol-side balance changes (aTokens, vault shares, cTokens, …).
///           5. Calls `module.withdraw(...)` as the `rebalancerBot` and asserts on
///              the Safe's underlying-asset balance recovery.
abstract contract BaseFork is Test {
    // ---- env / fork config ----
    /// @dev Picked to be after Sky / Sparklend / Spark Savings / Maple syrupUSDT /
    ///      Fluid fUSDT / MetaMorpho Steakhouse-USDT / Gauntlet-USDC-Core deployments.
    ///      Update if any protocol contract address changes upstream.
    uint256 internal constant FORK_BLOCK = 25025000;

    // ---- canonical mainnet asset addresses ----
    address internal constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address internal constant USDT = 0xdAC17F958D2ee523a2206206994597C13D831ec7;
    address internal constant DAI = 0x6B175474E89094C44Da98b954EedeAC495271d0F;
    address internal constant USDS = 0xdC035D45d973E3EC169d2276DDab16f1e407384F;
    address internal constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address internal constant USDE = 0x4c9EDD5852cd905f086C759E8383e09bff1E68B3;

    // ---- Safe v1.5.0 mainnet singleton (deployed bytecode lives on the fork) ----
    address internal constant SAFE_SINGLETON_V1_5_0 = 0x41675C099F32341bf84BFc5382aF534df5C7461a;

    // ---- test actors ----
    uint256 internal constant OWNER_PK = 0xA11CE;
    address internal OWNER;
    address internal REBALANCER_BOT;
    address internal UNAUTHORISED;

    // ---- deployed in baseSetUp ----
    Safe internal safe;
    SafeProxyFactory internal factory;

    function _baseSetUp() internal {
        // Resolve mainnet RPC: env var, else fall back to a public endpoint.
        vm.createSelectFork(vm.envOr("MAINNET_RPC_URL", string("https://ethereum-rpc.publicnode.com")), FORK_BLOCK);

        OWNER = vm.addr(OWNER_PK);
        REBALANCER_BOT = makeAddr("RebalancerBot");
        UNAUTHORISED = makeAddr("Unauthorised");

        vm.label(OWNER, "Owner");
        vm.label(REBALANCER_BOT, "RebalancerBot");
        vm.label(UNAUTHORISED, "Unauthorised");
        vm.label(USDC, "USDC");
        vm.label(USDT, "USDT");
        vm.label(DAI, "DAI");
        vm.label(USDS, "USDS");
        vm.label(WETH, "WETH");
        vm.label(USDE, "USDe");

        // Deploy a SafeProxyFactory locally; the proxy will delegate-call the singleton.
        factory = new SafeProxyFactory();

        // 1-of-1 Safe owned solely by OWNER.
        address[] memory owners = new address[](1);
        owners[0] = OWNER;
        bytes memory init = abi.encodeCall(
            ISafe.setup, (owners, 1, address(0), bytes(""), address(0), address(0), 0, payable(address(0)))
        );
        SafeProxy proxy = factory.createProxyWithNonce(SAFE_SINGLETON_V1_5_0, init, 0);
        safe = Safe(payable(address(proxy)));
        vm.label(address(safe), "Safe");

        assertEq(safe.getThreshold(), 1, "Safe threshold should be 1");
        assertEq(safe.getOwners().length, 1, "Safe should have one owner");
    }

    // ----------------------------------------------------------
    // Safe-tx execution (1-of-1, OWNER signs)
    // ----------------------------------------------------------

    function _execSafeTx(address to, uint256 value, bytes memory data, Enum.Operation op, string memory label)
        internal
    {
        bytes32 txHash = safe.getTransactionHash(
            to, value, data, op, 0, 0, 0, address(0), payable(address(0)), safe.nonce()
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(OWNER_PK, txHash);
        bytes memory signatures = abi.encodePacked(r, s, v);
        bool ok = safe.execTransaction(
            to, value, data, op, 0, 0, 0, address(0), payable(address(0)), signatures
        );
        require(ok, string.concat("Safe tx failed: ", label));
    }

    /// @notice Enable a module on the Safe via OWNER-signed Safe tx.
    function _enableModule(address module) internal {
        _execSafeTx(
            address(safe), 0, abi.encodeCall(safe.enableModule, (module)), Enum.Operation.Call, "enableModule"
        );
        assertTrue(safe.isModuleEnabled(module), "module should be enabled");
    }

    /// @notice Disable a module on the Safe via OWNER-signed Safe tx.
    /// @dev    Safe's `disableModule` requires the prev-module sentinel as the first arg.
    function _disableModule(address prevModule, address module) internal {
        _execSafeTx(
            address(safe),
            0,
            abi.encodeCall(safe.disableModule, (prevModule, module)),
            Enum.Operation.Call,
            "disableModule"
        );
        assertFalse(safe.isModuleEnabled(module), "module should be disabled");
    }

    // ----------------------------------------------------------
    // Funding helpers
    // ----------------------------------------------------------

    /// @notice Seed the Safe with `amount` of `asset`. Uses `deal` for ERC-20s with
    ///         the standard storage layout. For native ETH, callers should use
    ///         `vm.deal(address(safe), amount)` directly.
    function _fundSafe(address asset_, uint256 amount) internal {
        // Some tokens (USDT, USDC) require the `adjustBalance` form so totalSupply tracks
        // correctly. Foundry's `deal(token, who, amount, true)` does that.
        deal(asset_, address(safe), amount, true);
        assertEq(IERC20Min(asset_).balanceOf(address(safe)), amount, "Safe funded");
    }
}
