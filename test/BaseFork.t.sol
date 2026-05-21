// SPDX-License-Identifier: MIT
pragma solidity 0.8.25;

import {Test, console2} from "forge-std/Test.sol";

import {Safe} from "safe-contracts/Safe.sol";
import {SafeProxy} from "safe-contracts/proxies/SafeProxy.sol";
import {SafeProxyFactory} from "safe-contracts/proxies/SafeProxyFactory.sol";
import {Enum} from "safe-contracts/libraries/Enum.sol";
import {ISafe} from "safe-contracts/interfaces/ISafe.sol";

interface IERC20Min {
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
    function allowance(address, address) external view returns (uint256);
    function transfer(address, uint256) external returns (bool);
    function decimals() external view returns (uint8);
    function symbol() external view returns (string memory);
}

/// @notice Shared scaffolding for the v2 (3-tier) Auto-Rebalancer fork tests.
///
///         Topology under test:
///           ┌── Owner EOA ──┐
///           │               │ owns
///           │               ▼
///           │           User Safe (1-of-1, holds funds)
///           │               │
///           │               │ execTransactionFromModule (Call, value 0)
///           │               ▼
///           │   ┌───────────────────────────┐
///           │   │ Singleton per-protocol    │
///           │   │ Proxy (admin-managed,     │
///           │   │ shared across users)      │
///           │   └───────────┬───────────────┘
///           │               │ pulls/forwards
///           │               ▼
///           │      Live protocol (Aave V3, Comet, MetaMorpho, Maple, …)
///           │
///           └── deploys Safe + per-(Safe,Proxy) modules
abstract contract BaseFork is Test {
    uint256 internal constant FORK_BLOCK = 25025000;

    // Mainnet asset literals
    address internal constant USDC = 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48;
    address internal constant USDT = 0xdAC17F958D2ee523a2206206994597C13D831ec7;
    address internal constant DAI = 0x6B175474E89094C44Da98b954EedeAC495271d0F;
    address internal constant USDS = 0xdC035D45d973E3EC169d2276DDab16f1e407384F;
    address internal constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    address internal constant USDE = 0x4c9EDD5852cd905f086C759E8383e09bff1E68B3;

    address internal constant SAFE_SINGLETON_V1_5_0 = 0x41675C099F32341bf84BFc5382aF534df5C7461a;

    // Test actors
    uint256 internal constant OWNER_PK = 0xA11CE;
    address internal OWNER;
    address internal REBALANCER_BOT;
    address internal UNAUTHORISED;
    address internal PROXY_ADMIN;
    address internal FEE_RECIPIENT;

    Safe internal safe;
    SafeProxyFactory internal factory;

    function _baseSetUp() internal {
        vm.createSelectFork(vm.envOr("MAINNET_RPC_URL", string("https://ethereum-rpc.publicnode.com")), FORK_BLOCK);

        OWNER = vm.addr(OWNER_PK);
        REBALANCER_BOT = makeAddr("RebalancerBot");
        UNAUTHORISED = makeAddr("Unauthorised");
        PROXY_ADMIN = makeAddr("ProxyAdmin");
        FEE_RECIPIENT = makeAddr("FeeRecipient");

        vm.label(OWNER, "Owner");
        vm.label(REBALANCER_BOT, "RebalancerBot");
        vm.label(UNAUTHORISED, "Unauthorised");
        vm.label(PROXY_ADMIN, "ProxyAdmin");
        vm.label(FEE_RECIPIENT, "FeeRecipient");
        vm.label(USDC, "USDC");
        vm.label(USDT, "USDT");
        vm.label(DAI, "DAI");
        vm.label(USDS, "USDS");
        vm.label(USDE, "USDe");

        factory = new SafeProxyFactory();

        address[] memory owners = new address[](1);
        owners[0] = OWNER;
        bytes memory init = abi.encodeCall(
            ISafe.setup, (owners, 1, address(0), bytes(""), address(0), address(0), 0, payable(address(0)))
        );
        SafeProxy proxy = factory.createProxyWithNonce(SAFE_SINGLETON_V1_5_0, init, 0);
        safe = Safe(payable(address(proxy)));
        vm.label(address(safe), "Safe");
    }

    // Safe-tx execution (OWNER-signed 1-of-1)
    function _execSafeTx(address to, bytes memory data, string memory label) internal {
        bytes32 txHash = safe.getTransactionHash(
            to, 0, data, Enum.Operation.Call, 0, 0, 0, address(0), payable(address(0)), safe.nonce()
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(OWNER_PK, txHash);
        bytes memory sigs = abi.encodePacked(r, s, v);
        bool ok = safe.execTransaction(
            to, 0, data, Enum.Operation.Call, 0, 0, 0, address(0), payable(address(0)), sigs
        );
        require(ok, string.concat("Safe tx failed: ", label));
    }

    function _enableModule(address module) internal {
        _execSafeTx(address(safe), abi.encodeCall(safe.enableModule, (module)), "enableModule");
        assertTrue(safe.isModuleEnabled(module), "module should be enabled");
    }

    function _fundSafe(address asset_, uint256 amount) internal {
        deal(asset_, address(safe), amount, true);
        assertEq(IERC20Min(asset_).balanceOf(address(safe)), amount, "Safe funded");
    }
}
