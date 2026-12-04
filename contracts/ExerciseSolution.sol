// SPDX-License-Identifier: MIT
pragma solidity >=0.8.24;

import "./IExerciseSolution.sol";
import "./ILogic.sol";
import "./IUUPS.sol";
import "./IBeacon.sol";

// ==================== LOGICS (Niveaux 1, 2, 4) ====================

abstract contract LogicBase is ILogic {
    uint256 public value; // slot 0
    bytes32 internal constant INIT_SLOT = 0x9f1df0e9c2a44c5c8b6e7d3f12a3456789abcdef0123456789abcdef01234567;

    constructor() {
        assembly { sstore(INIT_SLOT, 1) }
    }

    function initialize(uint256 initialValue) external override {
        uint256 done;
        assembly { done := sload(INIT_SLOT) }
        require(done == 0, "already initialized");
        assembly { sstore(INIT_SLOT, 1) }
        value = initialValue;
    }

    function setValue(uint256 newValue) external override {
        value = newValue;
    }
}

contract LogicV1 is LogicBase {
    function version() external pure override returns (string memory) { return "v1"; }
}

contract LogicV2 is LogicBase {
    function version() external pure override returns (string memory) { return "v2"; }
}

contract LogicBroken is ILogic {
    uint256 public wrongSlot0; // slot 0 (ecrase par l'ancien value)
    uint256 public value;      // slot 1 (vierge -> lit 0)

    function initialize(uint256 initialValue) external override { value = initialValue; }
    function setValue(uint256 newValue) external override { value = newValue; }
    function version() external pure override returns (string memory) { return "vBROKEN"; }
}

// ==================== TRANSPARENT PROXY (Niveau 2) ====================

contract TransparentProxy {
    bytes32 private constant IMPL_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
    bytes32 private constant ADMIN_SLOT =
        0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    constructor(address initialImpl, address initialAdmin) {
        require(initialImpl.code.length > 0 && initialAdmin != address(0), "bad init");
        assembly {
            sstore(IMPL_SLOT, initialImpl)
            sstore(ADMIN_SLOT, initialAdmin)
        }
    }

    modifier ifAdmin() {
        if (msg.sender == _getAdmin()) { _; } else { _delegate(_getImpl()); }
    }

    function admin() external ifAdmin returns (address) { return _getAdmin(); }

    function upgradeTo(address newImpl) external ifAdmin {
        require(newImpl != address(0) && newImpl.code.length > 0, "invalid impl");
        assembly { sstore(IMPL_SLOT, newImpl) }
    }

    fallback() external payable { _fallback(); }
    receive() external payable { _fallback(); }

    function _fallback() internal {
        require(msg.sender != _getAdmin(), "admin cannot fallback");
        _delegate(_getImpl());
    }

    function _getImpl() internal view returns (address impl) { assembly { impl := sload(IMPL_SLOT) } }
    function _getAdmin() internal view returns (address adm) { assembly { adm := sload(ADMIN_SLOT) } }

    function _delegate(address impl) internal {
        assembly {
            calldatacopy(0, 0, calldatasize())
            let ok := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch ok
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }
}

// ==================== UUPS (Niveau 3) ====================

contract UUPSProxy {
    bytes32 private constant IMPL_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;

    constructor(address initialImpl, bytes memory initData) {
        require(initialImpl.code.length > 0, "invalid impl");
        assembly { sstore(IMPL_SLOT, initialImpl) }
        if (initData.length > 0) {
            (bool ok, ) = initialImpl.delegatecall(initData);
            require(ok, "uups init failed");
        }
    }

    fallback() external payable { _delegate(); }
    receive() external payable { _delegate(); }

    function _delegate() internal {
        assembly {
            let impl := sload(IMPL_SLOT)
            calldatacopy(0, 0, calldatasize())
            let ok := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch ok
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }
}

abstract contract UUPSLogicBase is LogicBase, IUUPS {
    bytes32 internal constant IMPL_SLOT =
        0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
    bytes32 internal constant ADMIN_SLOT =
        0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103;

    function initAdmin(address _admin) external {
        address cur;
        assembly { cur := sload(ADMIN_SLOT) }
        require(cur == address(0) && _admin != address(0), "admin set");
        assembly { sstore(ADMIN_SLOT, _admin) }
    }

    function proxiableUUID() external pure override returns (bytes32) { return IMPL_SLOT; }

    function upgradeTo(address newImpl) external override {
        address adm;
        assembly { adm := sload(ADMIN_SLOT) }
        require(msg.sender == adm, "not admin");
        require(newImpl != address(0) && newImpl.code.length > 0, "invalid impl");
        try IUUPS(newImpl).proxiableUUID() returns (bytes32 slot) {
            require(slot == IMPL_SLOT, "bad proxiableUUID");
        } catch {
            revert("not UUPS");
        }
        assembly { sstore(IMPL_SLOT, newImpl) }
    }
}

contract UUPSLogicV1 is UUPSLogicBase {
    function version() external pure override returns (string memory) { return "v1"; }
}

contract UUPSLogicV2 is UUPSLogicBase {
    function version() external pure override returns (string memory) { return "v2"; }
}

contract UUPSNonUpgradeable is LogicBase {
    function version() external pure override returns (string memory) { return "vNONUUPS"; }
}

// ==================== BEACON (Niveau 4) ====================

contract UpgradeableBeacon is IBeacon {
    address public immutable owner;
    address private _impl;

    constructor(address initialImpl, address initialOwner) {
        require(initialImpl.code.length > 0 && initialOwner != address(0), "bad init");
        _impl = initialImpl;
        owner = initialOwner;
    }

    function implementation() external view override returns (address) { return _impl; }

    function upgradeTo(address newImpl) external {
        require(msg.sender == owner, "not owner");
        require(newImpl != address(0) && newImpl.code.length > 0, "invalid impl");
        _impl = newImpl;
    }
}

contract BeaconProxy {
    bytes32 private constant BEACON_SLOT =
        0xa3f0ad74e5423aebfd80d3ef4346578335a9a72aeaee59ff6cb3582b35133d50;

    constructor(address beacon) {
        require(beacon.code.length > 0, "invalid beacon");
        assembly { sstore(BEACON_SLOT, beacon) }
    }

    fallback() external payable { _delegate(); }
    receive() external payable { _delegate(); }

    function _delegate() internal {
        address beacon;
        assembly { beacon := sload(BEACON_SLOT) }
        address impl = IBeacon(beacon).implementation();
        assembly {
            calldatacopy(0, 0, calldatasize())
            let ok := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch ok
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }
}

// ==================== FACADE ====================

contract ExerciseSolution is IExerciseSolution {
    address public immutable getMinimalProxyLogic;
    address public immutable getMinimalProxy;
    address public immutable getTransparentLogicV1;
    address public immutable getTransparentLogicV2;
    address public immutable getTransparentProxy;
    address public immutable getTransparentLogicBroken;
    address public immutable getUUPSLogicV1;
    address public immutable getUUPSLogicV2;
    address public immutable getUUPSProxy;
    address public immutable getUUPSNonUpgradeable;
    address public immutable getBeaconLogicV1;
    address public immutable getBeaconLogicV2;
    address public immutable getBeacon;
    address public immutable getBeaconProxyA;
    address public immutable getBeaconProxyB;

    constructor() {
        address v1 = address(new LogicV1());
        address v2 = address(new LogicV2());
        getMinimalProxyLogic = v1;

        bytes memory cloneCode = abi.encodePacked(
            hex"3d602d80600a3d3981f3",
            hex"363d3d373d3d3d363d73",
            v1,
            hex"5af43d82803e903d91602b57fd5bf3"
        );
        address clone;
        assembly { clone := create(0, add(cloneCode, 0x20), mload(cloneCode)) }
        require(clone != address(0), "clone failed");
        getMinimalProxy = clone;

        getTransparentLogicV1 = v1;
        getTransparentLogicV2 = v2;
        getTransparentProxy = address(new TransparentProxy(v1, msg.sender));
        getTransparentLogicBroken = address(new LogicBroken());

        address uv1 = address(new UUPSLogicV1());
        getUUPSLogicV1 = uv1;
        getUUPSLogicV2 = address(new UUPSLogicV2());
        getUUPSProxy = address(new UUPSProxy(uv1, abi.encodeCall(UUPSLogicBase.initAdmin, (msg.sender))));
        getUUPSNonUpgradeable = address(new UUPSNonUpgradeable());

        getBeaconLogicV1 = v1;
        getBeaconLogicV2 = v2;
        address b = address(new UpgradeableBeacon(v1, msg.sender));
        getBeacon = b;
        getBeaconProxyA = address(new BeaconProxy(b));
        getBeaconProxyB = address(new BeaconProxy(b));
    }
}