// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library ToxicTypes {
    bytes32 internal constant INVARIANT = keccak256("drosera.toxic-arbitrage-drain.v1");
    bytes32 internal constant R_DIVERGENCE = bytes32(uint256(1 << 0));
    bytes32 internal constant R_STALE_ORACLE = bytes32(uint256(1 << 1));
    bytes32 internal constant R_RESERVE_DRAIN = bytes32(uint256(1 << 2));
    bytes32 internal constant R_PROFIT_WINDOW = bytes32(uint256(1 << 3));
    bytes32 internal constant R_LIQUIDITY_COLLAPSE = bytes32(uint256(1 << 4));
    bytes32 internal constant R_BAD_WINDOW = bytes32(uint256(1 << 5));
    bytes32 internal constant R_BAD_READ = bytes32(uint256(1 << 6));

    struct Snapshot {
        uint256 schema; uint256 status; bytes32 invariantId; bytes32 environmentId; address market;
        uint256 blockNumber; uint256 blockTimestamp; uint256 protocolPrice; uint256 oraclePrice;
        uint256 ammSpotPrice; uint256 ammTwapPrice; uint256 protocolTokenBalance; uint256 poolLiquidity;
        uint256 recentVolume; uint256 estimatedArbitrageProfit; uint256 oracleUpdatedAt; uint256 feeBps;
        uint256 paused;
    }
    struct Incident {
        bytes32 invariantId; bytes32 environmentId; address market; bytes32 reasonBitmap;
        uint256 protocolPrice; uint256 marketPrice; uint256 divergenceBps; uint256 reserveLoss;
        uint256 liquidityDropBps; uint256 blockNumber;
    }
}

interface IToxicAdapter { function toxicArbitrageSnapshot() external view returns (ToxicTypes.Snapshot memory); }
interface IToxicEmergency {
    function pauseNewRisk(bytes calldata) external;
    function switchToConservativeOracle(bytes calldata) external;
    function enableCloseOnly(bytes calldata) external;
    function newRiskPaused() external view returns (bool);
    function conservativeOracle() external view returns (bool);
    function closeOnly() external view returns (bool);
}

contract ToxicArbitrageDrainGuardTrap {
    uint256 public constant REQUIRED_SAMPLES=3;
    uint256 public constant SIZE=18*32;
    uint256 public constant DIVERGENCE_BPS=300;
    uint256 public constant STALE_AGE=1 hours;
    uint256 public constant DRAIN_BPS=500;
    uint256 public constant LIQUIDITY_DROP_BPS=2_000;
    uint256 public constant SAFETY_BUFFER_BPS=100;
    bytes32 public constant ACTIONABLE=ToxicTypes.R_STALE_ORACLE|ToxicTypes.R_RESERVE_DRAIN|ToxicTypes.R_PROFIT_WINDOW|ToxicTypes.R_LIQUIDITY_COLLAPSE;
    address public immutable ADAPTER;
    bytes32 public immutable ENVIRONMENT_ID;
    constructor(address a,bytes32 e){ADAPTER=a;ENVIRONMENT_ID=e;}

    function collect() external view returns(bytes memory){
        try IToxicAdapter(ADAPTER).toxicArbitrageSnapshot() returns(ToxicTypes.Snapshot memory s){
            s.schema=1;s.invariantId=ToxicTypes.INVARIANT;s.environmentId=ENVIRONMENT_ID;s.blockNumber=block.number;s.blockTimestamp=block.timestamp;return abi.encode(s);
        }catch{ToxicTypes.Snapshot memory s;s.schema=1;s.status=1;s.invariantId=ToxicTypes.INVARIANT;s.environmentId=ENVIRONMENT_ID;s.blockNumber=block.number;return abi.encode(s);}
    }
    function shouldRespond(bytes[] calldata d) external pure returns(bool,bytes memory){
        if(d.length!=3)return(false,"");(bool a,ToxicTypes.Snapshot memory c)=_decode(d[0]);(bool b,ToxicTypes.Snapshot memory p)=_decode(d[1]);(bool x,ToxicTypes.Snapshot memory o)=_decode(d[2]);
        if(!a||!b||!x||!_window(c,p,o)||c.status!=0||c.paused!=0)return(false,"");bytes32 r=_reasons(c,p,o);if((r&ACTIONABLE)==0)return(false,"");return(true,abi.encode(_incident(c,p,r)));
    }
    function shouldAlert(bytes[] calldata d) external pure returns(bool,bytes memory){
        if(d.length!=3)return _synthetic(ToxicTypes.R_BAD_WINDOW);(bool a,ToxicTypes.Snapshot memory c)=_decode(d[0]);(bool b,ToxicTypes.Snapshot memory p)=_decode(d[1]);(bool x,ToxicTypes.Snapshot memory o)=_decode(d[2]);
        if(!a||!b||!x)return _synthetic(ToxicTypes.R_BAD_READ);bytes32 r=_reasons(c,p,o);if(!_window(c,p,o))r|=ToxicTypes.R_BAD_WINDOW;if(c.status!=0)r|=ToxicTypes.R_BAD_READ;if(r==0)return(false,"");return(true,abi.encode(_incident(c,p,r)));
    }
    function decodeIncident(bytes calldata r)external pure returns(ToxicTypes.Incident memory){return abi.decode(r,(ToxicTypes.Incident));}
    function _reasons(ToxicTypes.Snapshot memory c,ToxicTypes.Snapshot memory p,ToxicTypes.Snapshot memory o)internal pure returns(bytes32 r){
        uint256 div=_bps(c.protocolPrice,c.ammTwapPrice);if(div>DIVERGENCE_BPS)r|=ToxicTypes.R_DIVERGENCE;
        if(c.blockTimestamp>c.oracleUpdatedAt&&c.blockTimestamp-c.oracleUpdatedAt>STALE_AGE&&_bps(c.oraclePrice,c.ammTwapPrice)>DIVERGENCE_BPS)r|=ToxicTypes.R_STALE_ORACLE;
        if(p.protocolTokenBalance>c.protocolTokenBalance&&_bps(p.protocolTokenBalance-c.protocolTokenBalance,p.protocolTokenBalance)>=DRAIN_BPS&&div>DIVERGENCE_BPS)r|=ToxicTypes.R_RESERVE_DRAIN;
        uint256 cf=c.feeBps>type(uint256).max-SAFETY_BUFFER_BPS?type(uint256).max:c.feeBps+SAFETY_BUFFER_BPS;uint256 pf=p.feeBps>type(uint256).max-SAFETY_BUFFER_BPS?type(uint256).max:p.feeBps+SAFETY_BUFFER_BPS;uint256 oldestFee=o.feeBps>type(uint256).max-SAFETY_BUFFER_BPS?type(uint256).max:o.feeBps+SAFETY_BUFFER_BPS;
        if(div>cf&&_bps(p.protocolPrice,p.ammTwapPrice)>pf&&_bps(o.protocolPrice,o.ammTwapPrice)>oldestFee)r|=ToxicTypes.R_PROFIT_WINDOW;
        if(p.poolLiquidity>c.poolLiquidity&&_bps(p.poolLiquidity-c.poolLiquidity,p.poolLiquidity)>=LIQUIDITY_DROP_BPS&&div>DIVERGENCE_BPS)r|=ToxicTypes.R_LIQUIDITY_COLLAPSE;
    }
    function _bps(uint256 a,uint256 b)internal pure returns(uint256){if(a==0)return b==0?0:type(uint256).max;uint256 d=a>b?a-b:b-a;if(d>type(uint256).max/10_000)return type(uint256).max;return d*10_000/a;}
    function _window(ToxicTypes.Snapshot memory c,ToxicTypes.Snapshot memory p,ToxicTypes.Snapshot memory o)internal pure returns(bool){return c.schema==1&&p.schema==1&&o.schema==1&&c.invariantId==ToxicTypes.INVARIANT&&p.invariantId==ToxicTypes.INVARIANT&&o.invariantId==ToxicTypes.INVARIANT&&c.environmentId==p.environmentId&&p.environmentId==o.environmentId&&c.market==p.market&&p.market==o.market&&c.blockNumber>p.blockNumber&&p.blockNumber>o.blockNumber;}
    function _decode(bytes calldata r)internal pure returns(bool ok,ToxicTypes.Snapshot memory s){if(r.length!=SIZE)return(false,s);s.schema=_u(r,0);s.status=_u(r,1);s.invariantId=_w(r,2);s.environmentId=_w(r,3);s.market=_a(r,4);s.blockNumber=_u(r,5);s.blockTimestamp=_u(r,6);s.protocolPrice=_u(r,7);s.oraclePrice=_u(r,8);s.ammSpotPrice=_u(r,9);s.ammTwapPrice=_u(r,10);s.protocolTokenBalance=_u(r,11);s.poolLiquidity=_u(r,12);s.recentVolume=_u(r,13);s.estimatedArbitrageProfit=_u(r,14);s.oracleUpdatedAt=_u(r,15);s.feeBps=_u(r,16);s.paused=_u(r,17);return(true,s);}
    function _w(bytes calldata r,uint256 i)internal pure returns(bytes32 w){assembly{w:=calldataload(add(r.offset,mul(i,32)))}}function _u(bytes calldata r,uint256 i)internal pure returns(uint256){return uint256(_w(r,i));}function _a(bytes calldata r,uint256 i)internal pure returns(address){return address(uint160(_u(r,i)));}
    function _incident(ToxicTypes.Snapshot memory c,ToxicTypes.Snapshot memory p,bytes32 r)internal pure returns(ToxicTypes.Incident memory){uint256 loss=p.protocolTokenBalance>c.protocolTokenBalance?p.protocolTokenBalance-c.protocolTokenBalance:0;uint256 ld=p.poolLiquidity>c.poolLiquidity?_bps(p.poolLiquidity-c.poolLiquidity,p.poolLiquidity):0;return ToxicTypes.Incident(ToxicTypes.INVARIANT,c.environmentId,c.market,r,c.protocolPrice,c.ammTwapPrice,_bps(c.protocolPrice,c.ammTwapPrice),loss,ld,c.blockNumber);}
    function _synthetic(bytes32 r)internal pure returns(bool,bytes memory){return(true,abi.encode(ToxicTypes.Incident(ToxicTypes.INVARIANT,0,address(0),r,0,0,0,0,0,0)));}
}

contract ToxicArbitrageResponse {
    address public immutable drosera;address public immutable market;bytes32 public immutable environmentId;mapping(bytes32=>bool)public handled;
    error Invalid();error Duplicate();error Failed();
    constructor(address d,address m,bytes32 e){drosera=d;market=m;environmentId=e;}
    function handleIncident(ToxicTypes.Incident calldata i)external{if(msg.sender!=drosera||i.invariantId!=ToxicTypes.INVARIANT||i.environmentId!=environmentId||i.market!=market||market.code.length==0)revert Invalid();if((i.reasonBitmap&(ToxicTypes.R_STALE_ORACLE|ToxicTypes.R_RESERVE_DRAIN|ToxicTypes.R_PROFIT_WINDOW|ToxicTypes.R_LIQUIDITY_COLLAPSE))==0)revert Invalid();bytes32 h=keccak256(abi.encode(i));if(handled[h])revert Duplicate();handled[h]=true;IToxicEmergency(market).pauseNewRisk(abi.encode(i));IToxicEmergency(market).switchToConservativeOracle(abi.encode(i));IToxicEmergency(market).enableCloseOnly(abi.encode(i));if(!IToxicEmergency(market).newRiskPaused()||!IToxicEmergency(market).conservativeOracle()||!IToxicEmergency(market).closeOnly())revert Failed();}
}
