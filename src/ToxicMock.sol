// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;
import "./ToxicArbitrage.sol";
contract ToxicMarketMock is IToxicAdapter,IToxicEmergency{
    uint256 public protocolPrice=1e18;uint256 public oraclePrice=1e18;uint256 public ammSpotPrice=1e18;uint256 public ammTwapPrice=1e18;uint256 public protocolTokenBalance=1_000_000e18;uint256 public poolLiquidity=1_000_000e18;uint256 public recentVolume;uint256 public oracleUpdatedAt;uint256 public feeBps=30;bool public newRiskPaused;bool public conservativeOracle;bool public closeOnly;address public response;
    constructor(){oracleUpdatedAt=block.timestamp;}
    function setResponse(address r)external{response=r;}function setPrices(uint256 p,uint256 o,uint256 t)external{protocolPrice=p;oraclePrice=o;ammTwapPrice=t;}function setOracleUpdatedAt(uint256 t)external{oracleUpdatedAt=t;}function drain(uint256 x)external{protocolTokenBalance-=x;recentVolume+=x;}function collapse(uint256 x)external{poolLiquidity=x;}
    function pauseNewRisk(bytes calldata)external{require(msg.sender==response);newRiskPaused=true;}function switchToConservativeOracle(bytes calldata)external{require(msg.sender==response);conservativeOracle=true;}function enableCloseOnly(bytes calldata)external{require(msg.sender==response);closeOnly=true;}
    function toxicArbitrageSnapshot()external view returns(ToxicTypes.Snapshot memory s){s.market=address(this);s.protocolPrice=protocolPrice;s.oraclePrice=oraclePrice;s.ammSpotPrice=ammSpotPrice;s.ammTwapPrice=ammTwapPrice;s.protocolTokenBalance=protocolTokenBalance;s.poolLiquidity=poolLiquidity;s.recentVolume=recentVolume;s.oracleUpdatedAt=oracleUpdatedAt;s.feeBps=feeBps;s.paused=newRiskPaused?1:0;}
}

