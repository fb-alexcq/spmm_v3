import {
  loadFixture,
} from "@nomicfoundation/hardhat-toolbox/network-helpers";
import { expect } from "chai";
import hre, { ethers, upgrades } from "hardhat";

describe("WooPPV2", function () {
  async function deployWooPPV2Fixture() {
    const [owner, admin, gasSetter, pauser, feeRecipient, user] = await hre.ethers.getSigners();

    const [wethDecimals, wbtcDecimals, usdcDecimals] = [18, 8, 6];
    const [initWETHAmount, initWBTCAmount, initUSDCAmount] = ["1000", "10", "1000000"];
    const MintableERC20 = await hre.ethers.getContractFactory("MintableERC20");

    const weth = await MintableERC20.deploy("Wrapped Ether", "WETH", wethDecimals);
    const wbtc = await MintableERC20.deploy("Wrapped BTC", "WBTC", wbtcDecimals);
    const usdc = await MintableERC20.deploy("USD Coin", "USDC", usdcDecimals);

    const mintToSigners = [owner, admin, gasSetter, pauser, user];
    for (const mintToSigner of mintToSigners) {
      await weth.connect(mintToSigner).mint(ethers.parseUnits(initWETHAmount, wethDecimals));
      let wethBalance = await weth.balanceOf(mintToSigner.address);
      expect(wethBalance).to.equal(ethers.parseUnits(initWETHAmount, wethDecimals));
      
      await wbtc.connect(mintToSigner).mint(ethers.parseUnits(initWBTCAmount, wbtcDecimals));
      let wbtcBalance = await wbtc.balanceOf(mintToSigner.address);
      expect(wbtcBalance).to.equal(ethers.parseUnits(initWBTCAmount, wbtcDecimals));
      
      await usdc.connect(mintToSigner).mint(ethers.parseUnits(initUSDCAmount, usdcDecimals));
      let usdcBalance = await usdc.balanceOf(mintToSigner.address);
      expect(usdcBalance).to.equal(ethers.parseUnits(initUSDCAmount, usdcDecimals));
    }

    const WooracleV2_2 = await hre.ethers.getContractFactory("WooracleV2_2");
    const wooraclev2_2 = await WooracleV2_2.deploy(owner);
    console.log(`WooracleV2_2: ${await wooraclev2_2.getAddress()}`);

    const [wooraclePriceDecimals, wooracleSpreadDecimals, wooracleCoeffDecimals] = [8, 18, 18];
    const [wooracleWETHPrice, wooracleWETHSpread, wooracleWETHCoeff] = ["1750", "0.000941", "0.00000000166"];
    const [wooracleWBTCPrice, wooracleWBTCSpread, wooracleWBTCCoeff] = ["92000", "0.00105", "0.00000000166"];
    const [wooracleUSDCPrice, wooracleUSDCSpread, wooracleUSDCCoeff] = ["1", "0.9999826642", "0.00000001"];

    const MockV3Aggregator = await hre.ethers.getContractFactory("MockV3Aggregator");
    const wethOracle = await MockV3Aggregator.deploy(wooraclePriceDecimals, ethers.parseUnits(wooracleWETHPrice, wooraclePriceDecimals));
    console.log(`wethOracle: ${await wethOracle.getAddress()}`);
    expect(await wethOracle.decimals()).to.equal(wooraclePriceDecimals);
    expect(await wethOracle.latestAnswer()).to.equal(ethers.parseUnits(wooracleWETHPrice, wooraclePriceDecimals));

    const wbtcOracle = await MockV3Aggregator.deploy(wooraclePriceDecimals, ethers.parseUnits(wooracleWBTCPrice, wooraclePriceDecimals));
    console.log(`wbtcOracle: ${await wbtcOracle.getAddress()}`);
    expect(await wbtcOracle.decimals()).to.equal(wooraclePriceDecimals);
    expect(await wbtcOracle.latestAnswer()).to.equal(ethers.parseUnits(wooracleWBTCPrice, wooraclePriceDecimals));

    const usdcOracle = await MockV3Aggregator.deploy(wooraclePriceDecimals, ethers.parseUnits(wooracleUSDCPrice, wooraclePriceDecimals));
    console.log(`usdcOracle: ${await usdcOracle.getAddress()}`);
    expect(await usdcOracle.decimals()).to.equal(wooraclePriceDecimals);
    expect(await usdcOracle.latestAnswer()).to.equal(ethers.parseUnits(wooracleUSDCPrice, wooraclePriceDecimals));

    const [bound, boundDecimals, staleDuration] = ["0.025", 18, 120];

    await wooraclev2_2.setBound(ethers.parseUnits(bound, boundDecimals));
    expect(await wooraclev2_2.bound()).to.equal(ethers.parseUnits(bound, boundDecimals));

    await wooraclev2_2.setStaleDuration(staleDuration);
    expect(await wooraclev2_2.staleDuration()).to.equal(staleDuration);

    await wooraclev2_2.setQuoteToken(await usdc.getAddress(), await usdcOracle.getAddress());
    expect(await wooraclev2_2.quoteToken()).to.equal(await usdc.getAddress());

    await wooraclev2_2.setCLOracle(await weth.getAddress(), await wethOracle.getAddress(), false);
    let wethCLOracle = await wooraclev2_2.clOracles(await weth.getAddress());
    expect(wethCLOracle.oracle).to.equal(await wethOracle.getAddress());
    expect(wethCLOracle.decimal).to.equal(wooraclePriceDecimals);
    expect(wethCLOracle.cloPreferred).to.equal(false);

    await wooraclev2_2.setCLOracle(await wbtc.getAddress(), await wbtcOracle.getAddress(), false);
    let wbtcCLOracle = await wooraclev2_2.clOracles(await wbtc.getAddress());
    expect(wbtcCLOracle.oracle).to.equal(await wbtcOracle.getAddress());
    expect(wbtcCLOracle.decimal).to.equal(wooraclePriceDecimals);
    expect(wbtcCLOracle.cloPreferred).to.equal(false);

    await wooraclev2_2.setCLOracle(await usdc.getAddress(), await usdcOracle.getAddress(), false);
    let usdcCLOracle = await wooraclev2_2.clOracles(await usdc.getAddress());
    expect(usdcCLOracle.oracle).to.equal(await usdcOracle.getAddress());
    expect(usdcCLOracle.decimal).to.equal(wooraclePriceDecimals);
    expect(usdcCLOracle.cloPreferred).to.equal(false);

    await wooraclev2_2.setGuardian(owner.address, true);
    expect(await wooraclev2_2.isGuardian(owner.address)).to.equal(true);

    const [minRate, maxRate] = [0.9, 1.1];
    await wooraclev2_2.setRange(
      await weth.getAddress(),
      ethers.parseUnits((Number(wooracleWETHPrice) * minRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals),
      ethers.parseUnits((Number(wooracleWETHPrice) * maxRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals)
    );
    let wethPriceRange = await wooraclev2_2.priceRanges(await weth.getAddress());
    expect(wethPriceRange.min).to.equal(ethers.parseUnits((Number(wooracleWETHPrice) * minRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals));
    expect(wethPriceRange.max).to.equal(ethers.parseUnits((Number(wooracleWETHPrice) * maxRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals));

    await wooraclev2_2.setRange(
      await wbtc.getAddress(),
      ethers.parseUnits((Number(wooracleWBTCPrice) * minRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals),
      ethers.parseUnits((Number(wooracleWBTCPrice) * maxRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals)
    );
    let wbtcPriceRange = await wooraclev2_2.priceRanges(await wbtc.getAddress());
    expect(wbtcPriceRange.min).to.equal(ethers.parseUnits((Number(wooracleWBTCPrice) * minRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals));
    expect(wbtcPriceRange.max).to.equal(ethers.parseUnits((Number(wooracleWBTCPrice) * maxRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals));

    await wooraclev2_2.setRange(
      await usdc.getAddress(),
      ethers.parseUnits((Number(wooracleUSDCPrice) * minRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals),
      ethers.parseUnits((Number(wooracleUSDCPrice) * maxRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals)
    );
    let usdcPriceRange = await wooraclev2_2.priceRanges(await usdc.getAddress());
    expect(usdcPriceRange.min).to.equal(ethers.parseUnits((Number(wooracleUSDCPrice) * minRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals));
    expect(usdcPriceRange.max).to.equal(ethers.parseUnits((Number(wooracleUSDCPrice) * maxRate).toFixed(wooraclePriceDecimals), wooraclePriceDecimals));

    await wooraclev2_2.postState(
      await weth.getAddress(),
      ethers.parseUnits(wooracleWETHPrice, wooraclePriceDecimals),
      ethers.parseUnits(wooracleWETHSpread, wooracleSpreadDecimals),
      ethers.parseUnits(wooracleWETHCoeff, wooracleCoeffDecimals)
    );
    let wethState = await wooraclev2_2.state(await weth.getAddress());
    expect(wethState.price).to.equal(ethers.parseUnits(wooracleWETHPrice, wooraclePriceDecimals));
    expect(wethState.spread).to.equal(ethers.parseUnits(wooracleWETHSpread, wooracleSpreadDecimals));
    expect(wethState.coeff).to.equal(ethers.parseUnits(wooracleWETHCoeff, wooracleCoeffDecimals));

    await wooraclev2_2.postState(
      await wbtc.getAddress(),
      ethers.parseUnits(wooracleWBTCPrice, wooraclePriceDecimals),
      ethers.parseUnits(wooracleWBTCSpread, wooracleSpreadDecimals),
      ethers.parseUnits(wooracleWBTCCoeff, wooracleCoeffDecimals)
    );
    let wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
    expect(wbtcState.price).to.equal(ethers.parseUnits(wooracleWBTCPrice, wooraclePriceDecimals));
    expect(wbtcState.spread).to.equal(ethers.parseUnits(wooracleWBTCSpread, wooracleSpreadDecimals));
    expect(wbtcState.coeff).to.equal(ethers.parseUnits(wooracleWBTCCoeff, wooracleCoeffDecimals));

    await wooraclev2_2.postState(
      await usdc.getAddress(),
      ethers.parseUnits(wooracleUSDCPrice, wooraclePriceDecimals),
      ethers.parseUnits(wooracleUSDCSpread, wooracleSpreadDecimals),
      ethers.parseUnits(wooracleUSDCCoeff, wooracleCoeffDecimals)
    );
    let usdcState = await wooraclev2_2.state(await usdc.getAddress());
    expect(usdcState.price).to.equal(ethers.parseUnits(wooracleUSDCPrice, wooraclePriceDecimals));
    expect(usdcState.spread).to.equal(ethers.parseUnits(wooracleUSDCSpread, wooracleSpreadDecimals));
    expect(usdcState.coeff).to.equal(ethers.parseUnits(wooracleUSDCCoeff, wooracleCoeffDecimals));

    const WooPPV2 = await hre.ethers.getContractFactory("WooPPV2");
    const wooppv2 = await upgrades.deployProxy(WooPPV2, [owner.address, await usdc.getAddress(), await wooraclev2_2.getAddress(), feeRecipient.address]);
    await wooppv2.waitForDeployment();
    console.log(`WooPPV2 Proxy: ${await wooppv2.getAddress()}`);
    console.log(`WooPPV2 Implementation: ${await upgrades.erc1967.getImplementationAddress(await wooppv2.getAddress())}`);

    const [wethFeeRate, wethMaxGamma, wethMaxNotionalSwap, wethCapBal] = [25, "0.003", "1000000", "2000"];
    const [wbtcFeeRate, wbtcMaxGamma, wbtcMaxNotionalSwap, wbtcCapBal] = [25, "0.003", "1000000", "20"];
    const [usdcFeeRate, usdcMaxGamma, usdcMaxNotionalSwap, usdcCapBal] = [5, "0.0005", "1000000", "2000000"];
    const gammaDecimals = 18;
    const notionalSwapDecimals = usdcDecimals;

    await wooppv2.setTokenInfo(
      await weth.getAddress(),
      wethFeeRate,
      ethers.parseUnits(wethMaxGamma, gammaDecimals),
      ethers.parseUnits(wethMaxNotionalSwap, notionalSwapDecimals),
      ethers.parseUnits(wethCapBal, wethDecimals)
    );
    let wethTokenInfo = await wooppv2.tokenInfos(await weth.getAddress());
    expect(wethTokenInfo.feeRate).to.equal(wethFeeRate);
    expect(wethTokenInfo.maxGamma).to.equal(ethers.parseUnits(wethMaxGamma, gammaDecimals));
    expect(wethTokenInfo.maxNotionalSwap).to.equal(ethers.parseUnits(wethMaxNotionalSwap, notionalSwapDecimals));
    expect(wethTokenInfo.capBal).to.equal(ethers.parseUnits(wethCapBal, wethDecimals));

    await wooppv2.setTokenInfo(
      await wbtc.getAddress(),
      wbtcFeeRate,
      ethers.parseUnits(wbtcMaxGamma, gammaDecimals),
      ethers.parseUnits(wbtcMaxNotionalSwap, notionalSwapDecimals),
      ethers.parseUnits(wbtcCapBal, wbtcDecimals)
    );
    let wbtcTokenInfo = await wooppv2.tokenInfos(await wbtc.getAddress());
    expect(wbtcTokenInfo.feeRate).to.equal(wbtcFeeRate);
    expect(wbtcTokenInfo.maxGamma).to.equal(ethers.parseUnits(wbtcMaxGamma, gammaDecimals));
    expect(wbtcTokenInfo.maxNotionalSwap).to.equal(ethers.parseUnits(wbtcMaxNotionalSwap, notionalSwapDecimals));
    expect(wbtcTokenInfo.capBal).to.equal(ethers.parseUnits(wbtcCapBal, wbtcDecimals));

    await wooppv2.setTokenInfo(
      await usdc.getAddress(),
      usdcFeeRate,
      ethers.parseUnits(usdcMaxGamma, gammaDecimals),
      ethers.parseUnits(usdcMaxNotionalSwap, notionalSwapDecimals),
      ethers.parseUnits(usdcCapBal, usdcDecimals)
    );
    let usdcTokenInfo = await wooppv2.tokenInfos(await usdc.getAddress());
    expect(usdcTokenInfo.feeRate).to.equal(usdcFeeRate);
    expect(usdcTokenInfo.maxGamma).to.equal(ethers.parseUnits(usdcMaxGamma, gammaDecimals));
    expect(usdcTokenInfo.maxNotionalSwap).to.equal(ethers.parseUnits(usdcMaxNotionalSwap, notionalSwapDecimals));
    expect(usdcTokenInfo.capBal).to.equal(ethers.parseUnits(usdcCapBal, usdcDecimals));

    const feeData = await ethers.provider.getFeeData();
    console.log(`feeData.gasPrice?: ${feeData.gasPrice?.toString()}`);
    console.log(`feeData.maxFeePerGas?: ${feeData.maxFeePerGas?.toString()}`);
    console.log(`feeData.maxPriorityFeePerGas?: ${feeData.maxPriorityFeePerGas?.toString()}`);

    const maxGasPrice = (feeData.maxFeePerGas !== null ? feeData.maxFeePerGas : feeData.gasPrice) * BigInt("5");
    console.log(`maxGasPrice: ${maxGasPrice}`);
    await wooppv2.setMaxGasPrice(maxGasPrice);
    expect(await wooppv2.maxGasPrice()).to.equal(maxGasPrice);

    await wooraclev2_2.setWooPP(await wooppv2.getAddress());
    expect(await wooraclev2_2.wooPP()).to.equal(await wooppv2.getAddress());

    await wooraclev2_2.setAdmin(await wooppv2.getAddress(), true);
    expect(await wooraclev2_2.isAdmin(await wooppv2.getAddress())).to.equal(true);

    await weth.connect(owner).approve(await wooppv2.getAddress(), ethers.parseUnits(initWETHAmount, wethDecimals));
    await wooppv2.connect(owner).deposit(await weth.getAddress(), ethers.parseUnits(initWETHAmount, wethDecimals));
    wethTokenInfo = await wooppv2.tokenInfos(await weth.getAddress());
    expect(wethTokenInfo.reserve).to.equal(ethers.parseUnits(initWETHAmount, wethDecimals));

    await wbtc.connect(owner).approve(await wooppv2.getAddress(), ethers.parseUnits(initWBTCAmount, wbtcDecimals));
    await wooppv2.connect(owner).deposit(await wbtc.getAddress(), ethers.parseUnits(initWBTCAmount, wbtcDecimals));
    wbtcTokenInfo = await wooppv2.tokenInfos(await wbtc.getAddress());
    expect(wbtcTokenInfo.reserve).to.equal(ethers.parseUnits(initWBTCAmount, wbtcDecimals));

    await usdc.connect(owner).approve(await wooppv2.getAddress(), ethers.parseUnits(initUSDCAmount, usdcDecimals));
    await wooppv2.connect(owner).deposit(await usdc.getAddress(), ethers.parseUnits(initUSDCAmount, usdcDecimals));
    usdcTokenInfo = await wooppv2.tokenInfos(await usdc.getAddress());
    expect(usdcTokenInfo.reserve).to.equal(ethers.parseUnits(initUSDCAmount, usdcDecimals));

    await wooppv2.setUserPermission(admin, true, false, false);
    expect((await wooppv2.connect(owner).userPermissions(admin.address)).isAdmin).to.eq(true);
    expect((await wooppv2.connect(owner).userPermissions(admin.address)).isGasSetter).to.eq(false);
    expect((await wooppv2.connect(owner).userPermissions(admin.address)).isPauser).to.eq(false);

    await wooppv2.setUserPermission(gasSetter, false, true, false);
    expect((await wooppv2.connect(owner).userPermissions(gasSetter.address)).isAdmin).to.eq(false);
    expect((await wooppv2.connect(owner).userPermissions(gasSetter.address)).isGasSetter).to.eq(true);
    expect((await wooppv2.connect(owner).userPermissions(gasSetter.address)).isPauser).to.eq(false);

    await wooppv2.setUserPermission(pauser, false, false, true);
    expect((await wooppv2.connect(owner).userPermissions(pauser.address)).isAdmin).to.eq(false);
    expect((await wooppv2.connect(owner).userPermissions(pauser.address)).isGasSetter).to.eq(false);
    expect((await wooppv2.connect(owner).userPermissions(pauser.address)).isPauser).to.eq(true);

    expect((await wooppv2.connect(owner).userPermissions(user.address)).isAdmin).to.eq(false);
    expect((await wooppv2.connect(owner).userPermissions(user.address)).isGasSetter).to.eq(false);
    expect((await wooppv2.connect(owner).userPermissions(user.address)).isPauser).to.eq(false);

    return { weth, wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2, WooPPV2, owner, admin, gasSetter, pauser, feeRecipient, user };
  }

  describe("Deployment", function () {
    it("Should set the right variables", async function () {
      const { usdc, wooraclev2_2, wooppv2, owner, feeRecipient } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooraclev2_2.owner()).to.equal(owner.address);

      expect(await wooppv2.owner()).to.equal(owner.address);
      expect(await wooppv2.quoteToken()).to.equal(await usdc.getAddress());
      expect(await wooppv2.wooracle()).to.equal(await wooraclev2_2.getAddress());
      expect(await wooppv2.feeAddr()).to.equal(feeRecipient.address);
    });
  });

  describe("Query", function () {
    it("Should query the amount without exceeded max slippage", async function () {
      const { weth, wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2 } = await loadFixture(deployWooPPV2Fixture);

      const cexSpotFeeRate = 0.001;
      const maxSlippage = 0.002;
      const wethDecimals = await weth.decimals();
      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const wethState = await wooraclev2_2.state(await weth.getAddress());
      const wethPrice = Number(ethers.formatUnits(wethState.price, wooraclePriceDecimals));

      const wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
      const wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

      const sellWBTCAmounts = ["1", "5", "10"];
      for (const sellWBTCAmount of sellWBTCAmounts) {
        const toAmount = await wooppv2.query(await wbtc.getAddress(), await usdc.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
        const buyUSDCAmount = Number(ethers.formatUnits(toAmount, usdcDecimals));
        const benchmark = wbtcPrice * Number(sellWBTCAmount) * (1 - cexSpotFeeRate);
        expect(buyUSDCAmount).to.lessThan(benchmark);
        const slippage = (benchmark - buyUSDCAmount) / benchmark;
        expect(slippage).to.lessThan(maxSlippage);
        console.log(`Query selling ${sellWBTCAmount} WBTC for USDC: ${buyUSDCAmount}, slippage: ${slippage}`);
      }

      const sellUSDCAmounts = ["100000", "500000", "800000"];
      for (const sellUSDCAmount of sellUSDCAmounts) {
        const toAmount = await wooppv2.query(await usdc.getAddress(), await wbtc.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals));
        const buyWBTCAmount = Number(ethers.formatUnits(toAmount, wbtcDecimals));
        const benchmark = Number(sellUSDCAmount) / wbtcPrice * (1 - cexSpotFeeRate);
        expect(buyWBTCAmount).to.lessThan(benchmark);
        const slippage = (benchmark - buyWBTCAmount) / benchmark;
        expect(slippage).to.lessThan(maxSlippage);
        console.log(`Query selling ${sellUSDCAmount} USDC for WBTC: ${buyWBTCAmount}, slippage: ${slippage}`);
      }

      for (const sellWBTCAmount of sellWBTCAmounts) {
        const toAmount = await wooppv2.query(await wbtc.getAddress(), await weth.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
        const buyWETHAmount = Number(ethers.formatUnits(toAmount, wethDecimals));
        const benchmark = wbtcPrice * Number(sellWBTCAmount) * (1 - cexSpotFeeRate) / wethPrice;
        expect(buyWETHAmount).to.lessThan(benchmark);
        const slippage = (benchmark - buyWETHAmount) / benchmark;
        expect(slippage).to.lessThan(maxSlippage * 2);
        console.log(`Query selling ${sellWBTCAmount} WBTC for WETH: ${buyWETHAmount}, slippage: ${slippage}`);
      }
    });

    it("Should query reverted when exceeded token cap", async function () {
      const { wbtc, usdc, wooppv2 } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const sellWBTCAmount = "100";
      await expect(
        wooppv2.query(await wbtc.getAddress(), await usdc.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
      ).to.be.revertedWithCustomError(wooppv2, "CapExceeded");

      const sellUSDCAmount = "2000000";
      await expect(
        wooppv2.query(await usdc.getAddress(), await wbtc.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals))
      ).to.be.revertedWithCustomError(wooppv2, "CapExceeded");
    });

    it("Should query reverted when exceeded token balance", async function () {
      const { weth, wbtc, usdc, wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      await wooppv2.connect(owner).withdrawAll(await weth.getAddress());
      expect(await weth.balanceOf(wooppv2)).to.equal(0);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const sellWBTCAmount = "10";
      await expect(
        wooppv2.query(await wbtc.getAddress(), await weth.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
      ).to.be.revertedWithCustomError(wooppv2, "InsufficientToToken");

      const sellUSDCAmount = "500000";
      await expect(
        wooppv2.query(await usdc.getAddress(), await weth.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals))
      ).to.be.revertedWithCustomError(wooppv2, "InsufficientToToken");
    });

    it("Should query reverted when swap fee exceeded quote token balance", async function () {
      const { weth, wbtc, usdc, wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      await wooppv2.connect(owner).withdrawAll(await usdc.getAddress());
      expect(await usdc.balanceOf(wooppv2)).to.equal(0);

      const wethDecimals = await weth.decimals();
      const wbtcDecimals = await wbtc.decimals();

      const sellWBTCAmount = "10";
      await expect(
        wooppv2.query(await wbtc.getAddress(), await usdc.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
      ).to.be.revertedWithCustomError(wooppv2, "InsufficientQuoteTokenForSwapFee");

      const sellWETHAmount = "100";
      await expect(
        wooppv2.query(await weth.getAddress(), await usdc.getAddress(), ethers.parseUnits(sellWETHAmount, wethDecimals))
      ).to.be.revertedWithCustomError(wooppv2, "InsufficientQuoteTokenForSwapFee");

      await expect(
        wooppv2.query(await wbtc.getAddress(), await weth.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
      ).to.be.revertedWithCustomError(wooppv2, "InsufficientQuoteTokenForSwapFee");
    });

    it("Should trying to query the amount succeed without any reserve or cap errors", async function () {
      const { weth, wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      const cexSpotFeeRate = 0.001;
      const maxSlippage = 0.002;
      const wethDecimals = await weth.decimals();
      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const tokens = [weth, wbtc, usdc];
      for (const token of tokens) {
        await wooppv2.connect(owner).withdrawAll(await token.getAddress());
        expect(await token.balanceOf(wooppv2)).to.equal(0);
      }

      const wethState = await wooraclev2_2.state(await weth.getAddress());
      const wethPrice = Number(ethers.formatUnits(wethState.price, wooraclePriceDecimals));

      const wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
      const wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

      const sellWBTCAmounts = ["1", "5", "10"];
      for (const sellWBTCAmount of sellWBTCAmounts) {
        await expect(
          wooppv2.query(await wbtc.getAddress(), await usdc.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
        ).to.be.revertedWithCustomError(wooppv2, "InsufficientQuoteTokenForSwapFee");

        const toAmount = await wooppv2.tryQuery(await wbtc.getAddress(), await usdc.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
        const buyUSDCAmount = Number(ethers.formatUnits(toAmount, usdcDecimals));
        const benchmark = wbtcPrice * Number(sellWBTCAmount) * (1 - cexSpotFeeRate);
        expect(buyUSDCAmount).to.lessThan(benchmark);
        const slippage = (benchmark - buyUSDCAmount) / benchmark;
        expect(slippage).to.lessThan(maxSlippage);
        console.log(`Query selling ${sellWBTCAmount} WBTC for USDC: ${buyUSDCAmount}, slippage: ${slippage}`);
      }

      const sellUSDCAmounts = ["100000", "500000", "800000"];
      for (const sellUSDCAmount of sellUSDCAmounts) {
        await expect(
          wooppv2.query(await usdc.getAddress(), await wbtc.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals))
        ).to.be.revertedWithCustomError(wooppv2, "InsufficientToToken");

        const toAmount = await wooppv2.tryQuery(await usdc.getAddress(), await wbtc.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals));
        const buyWBTCAmount = Number(ethers.formatUnits(toAmount, wbtcDecimals));
        const benchmark = Number(sellUSDCAmount) / wbtcPrice * (1 - cexSpotFeeRate);
        expect(buyWBTCAmount).to.lessThan(benchmark);
        const slippage = (benchmark - buyWBTCAmount) / benchmark;
        expect(slippage).to.lessThan(maxSlippage);
        console.log(`Query selling ${sellUSDCAmount} USDC for WBTC: ${buyWBTCAmount}, slippage: ${slippage}`);
      }

      for (const sellWBTCAmount of sellWBTCAmounts) {
        await expect(
          wooppv2.query(await wbtc.getAddress(), await weth.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
        ).to.be.revertedWithCustomError(wooppv2, "InsufficientQuoteTokenForSwapFee");

        const toAmount = await wooppv2.tryQuery(await wbtc.getAddress(), await weth.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
        const buyWETHAmount = Number(ethers.formatUnits(toAmount, wethDecimals));
        const benchmark = wbtcPrice * Number(sellWBTCAmount) * (1 - cexSpotFeeRate) / wethPrice;
        expect(buyWETHAmount).to.lessThan(benchmark);
        const slippage = (benchmark - buyWETHAmount) / benchmark;
        expect(slippage).to.lessThan(maxSlippage * 2);
        console.log(`Query selling ${sellWBTCAmount} WBTC for WETH: ${buyWETHAmount}, slippage: ${slippage}`);
      }
    });

    it("Should trying to query the amount reverted when token is invalid", async function () {
      const { wbtc, wooppv2 } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      
      const zeroAddress = "0x0000000000000000000000000000000000000000";
      const sellWBTCAmount = "1";
      await expect(
        wooppv2.tryQuery(await wbtc.getAddress(), zeroAddress, ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
      ).to.be.reverted;

      await expect(
        wooppv2.tryQuery(zeroAddress, await wbtc.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
      ).to.be.reverted;

      await expect(
        wooppv2.tryQuery(zeroAddress, zeroAddress, ethers.parseUnits(sellWBTCAmount, wbtcDecimals))
      ).to.be.reverted;
    });
  });

  describe("Swap", function () {
    it("Should swap succeed when selling base token", async function () {
      const { wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const swapSlippage = 0.99;

      const sellWBTCAmounts = ["1", "3", "5"];
      for (const sellWBTCAmount of sellWBTCAmounts) {
        const prevUserWBTC = await wbtc.balanceOf(user.address);
        const prevUserUSDC = await usdc.balanceOf(user.address);
        const prevUnclaimedFee = await wooppv2.unclaimedFee();
        const prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
        const prevUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());

        const wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
        const wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

        const toAmount = await wooppv2.query(await wbtc.getAddress(), await usdc.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
        const buyUSDCAmount = Number(ethers.formatUnits(toAmount, usdcDecimals));
        await wbtc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));

        const minToAmount = ethers.parseUnits(
          (wbtcPrice * Number(sellWBTCAmount) * swapSlippage).toFixed(Number(usdcDecimals)),
          usdcDecimals
        );
        console.log(`toAmount: ${toAmount}, minToAmount: ${minToAmount}`);
        await wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await usdc.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          minToAmount,
          user.address,
          user.address
        );

        console.log(`Query selling ${sellWBTCAmount} WBTC for USDC: ${buyUSDCAmount}`);

        const postUnclaimedFee = await wooppv2.unclaimedFee();
        console.log(`unclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);
        
        const swapFee = postUnclaimedFee - prevUnclaimedFee;

        const postUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());
        console.log(`usdc.balanceOf(wooppv2): ${ethers.formatUnits(await usdc.balanceOf(await wooppv2.getAddress()), usdcDecimals)}`);
        console.log(`postUSDCPoolSize: ${ethers.formatUnits(postUSDCPoolSize, usdcDecimals)}`);
        console.log(`USDC poolSize delta: ${ethers.formatUnits(postUSDCPoolSize - prevUSDCPoolSize, usdcDecimals)}`);

        console.log(`prevUnclaimedFee: ${ethers.formatUnits(prevUnclaimedFee, usdcDecimals)}, postUnclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);
        expect(prevUSDCPoolSize - postUSDCPoolSize - swapFee).to.equal(toAmount);

        const postUserUSDC = await usdc.balanceOf(user.address);
        expect(prevUSDCPoolSize - postUSDCPoolSize - swapFee).to.equal(postUserUSDC - prevUserUSDC);

        const postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
        expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(ethers.parseUnits(sellWBTCAmount, wbtcDecimals));

        const postUserWBTC = await wbtc.balanceOf(user.address);
        expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(prevUserWBTC - postUserWBTC);

        console.log(`prevUserUSDC: ${prevUserUSDC}, postUserUSDC: ${postUserUSDC}`);
        console.log(`prevUserWBTC: ${prevUserWBTC}, postUserWBTC: ${postUserWBTC}`);

        console.log(`prevUSDCPoolSize: ${prevUSDCPoolSize}, postUSDCPoolSize: ${postUSDCPoolSize}`);
        console.log(`prevWBTCPoolSize: ${prevWBTCPoolSize}, postWBTCPoolSize: ${postWBTCPoolSize}`);
      }
    });

    it("Should swap reverted when selling base token", async function () {
      const { wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const zeroAddress = "0x0000000000000000000000000000000000000000";
      const sellWBTCAmount = "1";
      await expect(
        wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await usdc.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "InsufficientBaseToken");

      await expect(
        wooppv2.connect(user).swap(
          zeroAddress,
          await usdc.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "InvalidBaseToken");

      await expect(
        wooppv2.connect(user).swap(
          await usdc.getAddress(),
          await usdc.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "BaseQuoteConflict");

      await expect(
        wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await usdc.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          0,
          zeroAddress,
          zeroAddress
        )
      ).to.be.revertedWithCustomError(wooppv2, "InvalidTo");

      await wbtc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));

      const wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
      const wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

      const minToAmount = ethers.parseUnits(
        (wbtcPrice * Number(sellWBTCAmount)).toFixed(Number(usdcDecimals)),
        usdcDecimals
      );

      await expect(
        wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await usdc.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          minToAmount,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "QuoteAmountIsNotEnough");
    });

    it("Should swap succeed when selling quote token", async function () {
      const { wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const swapSlippage = 0.99;

      const sellUSDCAmounts = ["10000", "50000", "80000"];
      for (const sellUSDCAmount of sellUSDCAmounts) {
        const prevUserUSDC = await usdc.balanceOf(user.address);
        const prevUserWBTC = await wbtc.balanceOf(user.address);
        const prevUnclaimedFee = await wooppv2.unclaimedFee();
        const prevUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());
        const prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());

        const wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
        const wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

        const toAmount = await wooppv2.query(await usdc.getAddress(), await wbtc.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals));
        const buyWBTCAmount = Number(ethers.formatUnits(toAmount, wbtcDecimals));
        await usdc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals));

        const minToAmount = ethers.parseUnits(
          (Number(sellUSDCAmount) / wbtcPrice * swapSlippage).toFixed(Number(wbtcDecimals)),
          wbtcDecimals
        );
        console.log(`toAmount: ${toAmount}, minToAmount: ${minToAmount}`);
        await wooppv2.connect(user).swap(
          await usdc.getAddress(),
          await wbtc.getAddress(),
          ethers.parseUnits(sellUSDCAmount, usdcDecimals),
          minToAmount,
          user.address,
          user.address
        );

        console.log(`Query selling ${sellUSDCAmount} USDC for WBTC: ${buyWBTCAmount}`);

        const postUnclaimedFee = await wooppv2.unclaimedFee();
        console.log(`unclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);
        
        const swapFee = postUnclaimedFee - prevUnclaimedFee;

        const postUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());
        console.log(`usdc.balanceOf(wooppv2): ${ethers.formatUnits(await usdc.balanceOf(await wooppv2.getAddress()), usdcDecimals)}`);
        console.log(`postUSDCPoolSize: ${ethers.formatUnits(postUSDCPoolSize, usdcDecimals)}`);
        console.log(`USDC poolSize delta: ${ethers.formatUnits(prevUSDCPoolSize - postUSDCPoolSize, usdcDecimals)}`);

        console.log(`prevUnclaimedFee: ${ethers.formatUnits(prevUnclaimedFee, usdcDecimals)}, postUnclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);
        expect(postUSDCPoolSize - prevUSDCPoolSize + swapFee).to.equal(ethers.parseUnits(sellUSDCAmount, usdcDecimals));

        const postUserUSDC = await usdc.balanceOf(user.address);
        expect(postUSDCPoolSize - prevUSDCPoolSize + swapFee).to.equal(prevUserUSDC - postUserUSDC);

        const postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
        expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(toAmount);

        const postUserWBTC = await wbtc.balanceOf(user.address);
        expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(postUserWBTC - prevUserWBTC);

        console.log(`prevUserUSDC: ${prevUserUSDC}, postUserUSDC: ${postUserUSDC}`);
        console.log(`prevUserWBTC: ${prevUserWBTC}, postUserWBTC: ${postUserWBTC}`);

        console.log(`prevUSDCPoolSize: ${prevUSDCPoolSize}, postUSDCPoolSize: ${postUSDCPoolSize}`);
        console.log(`prevWBTCPoolSize: ${prevWBTCPoolSize}, postWBTCPoolSize: ${postWBTCPoolSize}`);
      }
    });

    it("Should swap reverted when selling quote token", async function () {
      const { wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const zeroAddress = "0x0000000000000000000000000000000000000000";
      const sellUSDCAmount = "10000";
      await expect(
        wooppv2.connect(user).swap(
          await usdc.getAddress(),
          await wbtc.getAddress(),
          ethers.parseUnits(sellUSDCAmount, usdcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "InsufficientQuoteToken");

      await expect(
        wooppv2.connect(user).swap(
          await usdc.getAddress(),
          zeroAddress,
          ethers.parseUnits(sellUSDCAmount, usdcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "InvalidBaseToken");

      await expect(
        wooppv2.connect(user).swap(
          await usdc.getAddress(),
          await usdc.getAddress(),
          ethers.parseUnits(sellUSDCAmount, usdcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "BaseQuoteConflict");

      await expect(
        wooppv2.connect(user).swap(
          await usdc.getAddress(),
          await wbtc.getAddress(),
          ethers.parseUnits(sellUSDCAmount, usdcDecimals),
          0,
          zeroAddress,
          zeroAddress
        )
      ).to.be.revertedWithCustomError(wooppv2, "InvalidTo");

      await usdc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellUSDCAmount, usdcDecimals));

      const wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
      const wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

      const minToAmount = ethers.parseUnits(
        (Number(sellUSDCAmount) / wbtcPrice).toFixed(Number(wbtcDecimals)),
        wbtcDecimals
      );

      await expect(
        wooppv2.connect(user).swap(
          await usdc.getAddress(),
          await wbtc.getAddress(),
          ethers.parseUnits(sellUSDCAmount, usdcDecimals),
          minToAmount,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "BaseAmountIsNotEnough");
    });

    it("Should swap succeed when selling base token to buy base token", async function () {
      const { weth, wbtc, usdc, wooraclev2_2, wooraclePriceDecimals, wooppv2, user } = await loadFixture(deployWooPPV2Fixture);

      const wethDecimals = await weth.decimals();
      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();
      
      const swapSlippage = 0.99;

      const sellWBTCAmounts = ["1", "3", "5"];
      for (const sellWBTCAmount of sellWBTCAmounts) {
        const prevUserWETH = await weth.balanceOf(user.address);
        const prevUserWBTC = await wbtc.balanceOf(user.address);
        const prevUnclaimedFee = await wooppv2.unclaimedFee();
        const prevWETHPoolSize = await wooppv2.poolSize(await weth.getAddress());
        const prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
        const prevUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());

        let wethState = await wooraclev2_2.state(await weth.getAddress());
        let wethPrice = Number(ethers.formatUnits(wethState.price, wooraclePriceDecimals));

        let wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
        let wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

        const toAmount = await wooppv2.query(await wbtc.getAddress(), await weth.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
        const buyWETHAmount = Number(ethers.formatUnits(toAmount, wethDecimals));
        await wbtc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));

        const minToAmount = ethers.parseUnits(
          (wbtcPrice * Number(sellWBTCAmount) / wethPrice * swapSlippage).toFixed(Number(wethDecimals)),
          wethDecimals
        );
        console.log(`toAmount: ${toAmount}, minToAmount: ${minToAmount}`);
        await wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await weth.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          minToAmount,
          user.address,
          user.address
        );

        console.log(`Query sell ${sellWBTCAmount} WBTC for WETH: ${buyWETHAmount}`);

        const postUnclaimedFee = await wooppv2.unclaimedFee();
        console.log(`unclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);

        const swapFee = postUnclaimedFee - prevUnclaimedFee;

        const postUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());
        console.log(`usdc.balanceOf(wooppv2): ${ethers.formatUnits(await usdc.balanceOf(await wooppv2.getAddress()), usdcDecimals)}`);
        console.log(`postUSDCPoolSize: ${ethers.formatUnits(postUSDCPoolSize, usdcDecimals)}`);
        console.log(`USDC poolSize delta: ${ethers.formatUnits(postUSDCPoolSize - prevUSDCPoolSize, usdcDecimals)}`);

        console.log(`prevUnclaimedFee: ${ethers.formatUnits(prevUnclaimedFee, usdcDecimals)}, postUnclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);
        expect(prevUSDCPoolSize - postUSDCPoolSize).to.equal(swapFee);

        const postUserWETH = await weth.balanceOf(user.address);

        const postWETHPoolSize = await wooppv2.poolSize(await weth.getAddress());
        const postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
        expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(ethers.parseUnits(sellWBTCAmount, wbtcDecimals));

        const postUserWBTC = await wbtc.balanceOf(user.address);
        expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(prevUserWBTC - postUserWBTC);

        console.log(`prevUserWETH: ${prevUserWETH}, postUserWETH: ${postUserWETH}`);
        console.log(`prevUserWBTC: ${prevUserWBTC}, postUserWBTC: ${postUserWBTC}`);

        console.log(`prevWETHPoolSize: ${prevWETHPoolSize}, postWETHPoolSize: ${postWETHPoolSize}`);
        console.log(`prevWBTCPoolSize: ${prevWBTCPoolSize}, postWBTCPoolSize: ${postWBTCPoolSize}`);
        console.log(`prevUSDCPoolSize: ${prevUSDCPoolSize}, postUSDCPoolSize: ${postUSDCPoolSize}`);
      }

      const sellWETHAmounts = ["1", "3", "5"];
      for (const sellWETHAmount of sellWETHAmounts) {
        const prevUserWETH = await weth.balanceOf(user.address);
        const prevUserWBTC = await wbtc.balanceOf(user.address);
        const prevUnclaimedFee = await wooppv2.unclaimedFee();
        const prevWETHPoolSize = await wooppv2.poolSize(await weth.getAddress());
        const prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
        const prevUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());

        let wethState = await wooraclev2_2.state(await weth.getAddress());
        let wethPrice = Number(ethers.formatUnits(wethState.price, wooraclePriceDecimals));

        let wbtcState = await wooraclev2_2.state(await wbtc.getAddress());
        let wbtcPrice = Number(ethers.formatUnits(wbtcState.price, wooraclePriceDecimals));

        const toAmount = await wooppv2.query(await weth.getAddress(), await wbtc.getAddress(), ethers.parseUnits(sellWETHAmount, wethDecimals));
        const buyWBTCAmount = Number(ethers.formatUnits(toAmount, wethDecimals));
        await weth.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellWETHAmount, wethDecimals));

        const minToAmount = ethers.parseUnits(
          (wethPrice * Number(sellWETHAmount) / wbtcPrice * swapSlippage).toFixed(Number(wbtcDecimals)),
          wbtcDecimals
        );
        console.log(`toAmount: ${toAmount}, minToAmount: ${minToAmount}`);
        await wooppv2.connect(user).swap(
          await weth.getAddress(),
          await wbtc.getAddress(),
          ethers.parseUnits(sellWETHAmount, wethDecimals),
          minToAmount,
          user.address,
          user.address
        );

        console.log(`Query sell ${sellWETHAmount} WETH for WBTC: ${buyWBTCAmount}`);

        const postUnclaimedFee = await wooppv2.unclaimedFee();
        console.log(`unclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);

        const swapFee = postUnclaimedFee - prevUnclaimedFee;

        const postUSDCPoolSize = await wooppv2.poolSize(await usdc.getAddress());
        console.log(`usdc.balanceOf(wooppv2): ${ethers.formatUnits(await usdc.balanceOf(await wooppv2.getAddress()), usdcDecimals)}`);
        console.log(`postUSDCPoolSize: ${ethers.formatUnits(postUSDCPoolSize, usdcDecimals)}`);
        console.log(`USDC poolSize delta: ${ethers.formatUnits(postUSDCPoolSize - prevUSDCPoolSize, usdcDecimals)}`);

        console.log(`prevUnclaimedFee: ${ethers.formatUnits(prevUnclaimedFee, usdcDecimals)}, postUnclaimedFee: ${ethers.formatUnits(postUnclaimedFee, usdcDecimals)}`);
        expect(prevUSDCPoolSize - postUSDCPoolSize).to.equal(swapFee);

        const postUserWBTC = await wbtc.balanceOf(user.address);

        const postWETHPoolSize = await wooppv2.poolSize(await weth.getAddress());
        const postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
        expect(postWETHPoolSize - prevWETHPoolSize).to.equal(ethers.parseUnits(sellWETHAmount, wethDecimals));

        const postUserWETH = await weth.balanceOf(user.address);
        expect(postWETHPoolSize - prevWETHPoolSize).to.equal(prevUserWETH - postUserWETH);

        console.log(`prevUserWETH: ${prevUserWETH}, postUserWETH: ${postUserWETH}`);
        console.log(`prevUserWBTC: ${prevUserWBTC}, postUserWBTC: ${postUserWBTC}`);

        console.log(`prevWETHPoolSize: ${prevWETHPoolSize}, postWETHPoolSize: ${postWETHPoolSize}`);
        console.log(`prevWBTCPoolSize: ${prevWBTCPoolSize}, postWBTCPoolSize: ${postWBTCPoolSize}`);
        console.log(`prevUSDCPoolSize: ${prevUSDCPoolSize}, postUSDCPoolSize: ${postUSDCPoolSize}`);
      }
    });

    it("Should swap reverted when selling base token to buy base token", async function () {
      const { weth, wbtc, usdc, wooppv2, owner, user } = await loadFixture(deployWooPPV2Fixture);

      const wethDecimals = await weth.decimals();
      const wbtcDecimals = await wbtc.decimals();

      await wooppv2.connect(owner).withdrawAll(await weth.getAddress());
      expect(await weth.balanceOf(wooppv2)).to.equal(0);

      const sellWBTCAmount = "1";
      await wbtc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
      await expect(
        wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await weth.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithPanic("0x11"); // Arithmetic operation overflowed outside of an unchecked block

      const ownerWETH = await weth.balanceOf(owner.address);
      await weth.connect(owner).approve(await wooppv2.getAddress(), ownerWETH);
      await wooppv2.connect(owner).depositAll(await weth.getAddress());
      expect(await weth.balanceOf(await wooppv2.getAddress())).to.equal(ownerWETH);

      const prevUserWETH = await weth.balanceOf(user.address);
      await wooppv2.connect(user).swap(
        await wbtc.getAddress(),
        await weth.getAddress(),
        ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
        0,
        user.address,
        user.address
      );
      const postUserWETH = await weth.balanceOf(user.address);
      console.log(`postUserWETH - prevUserWETH: ${ethers.formatUnits(postUserWETH - prevUserWETH, wethDecimals)}`);
      expect(postUserWETH - prevUserWETH).to.greaterThan(0);

      const unclaimedFee = await wooppv2.unclaimedFee();
      await wooppv2.connect(owner).withdrawAll(await usdc.getAddress());
      expect(await usdc.balanceOf(wooppv2)).to.equal(unclaimedFee);

      await wbtc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(sellWBTCAmount, wbtcDecimals));
      await expect(
        wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await weth.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithPanic("0x11"); // Arithmetic operation overflowed outside of an unchecked block

      await expect(
        wooppv2.connect(user).swap(
          await wbtc.getAddress(),
          await wbtc.getAddress(),
          ethers.parseUnits(sellWBTCAmount, wbtcDecimals),
          0,
          user.address,
          user.address
        )
      ).to.be.revertedWithCustomError(wooppv2, "Base1Base2Conflict");
    });

    it("Should return the accurate balance", async function () {
      const { wbtc, usdc, wooppv2, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const wbtcBalance = await wooppv2.balance(await wbtc.getAddress());
      const usdcBalance = await wooppv2.balance(await usdc.getAddress());

      const [transferWBTCAmount, transferUSDCAmount] = ["1", "10000"];
      await wbtc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(transferWBTCAmount, wbtcDecimals));
      expect(await wooppv2.balance(await wbtc.getAddress())).to.equal(wbtcBalance + ethers.parseUnits(transferWBTCAmount, wbtcDecimals));

      await usdc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(transferUSDCAmount, usdcDecimals));
      expect(await wooppv2.balance(await usdc.getAddress())).to.equal(usdcBalance + ethers.parseUnits(transferUSDCAmount, usdcDecimals));
    });

    it("Should revert the balance when token is not ERC20", async function () {
      const { wooppv2 } = await loadFixture(deployWooPPV2Fixture);

      const zeroAddress = "0x0000000000000000000000000000000000000000";
      await expect(wooppv2.balance(zeroAddress)).to.be.revertedWithCustomError(wooppv2, "FailedToCallBalanceOf");
    });

    it("Should return the accurate pool size", async function () {
      const { wbtc, usdc, wooppv2, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();
      const usdcDecimals = await usdc.decimals();

      const wbtcBalance = await wooppv2.balance(await wbtc.getAddress());
      const usdcBalance = await wooppv2.balance(await usdc.getAddress());

      const [transferWBTCAmount, transferUSDCAmount] = ["1", "10000"];
      await wbtc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(transferWBTCAmount, wbtcDecimals));
      expect(await wooppv2.balance(await wbtc.getAddress())).to.equal(wbtcBalance + ethers.parseUnits(transferWBTCAmount, wbtcDecimals));

      await usdc.connect(user).transfer(await wooppv2.getAddress(), ethers.parseUnits(transferUSDCAmount, usdcDecimals));
      expect(await wooppv2.balance(await usdc.getAddress())).to.equal(usdcBalance + ethers.parseUnits(transferUSDCAmount, usdcDecimals));
    });
  });

  describe("Permission", function () {
    it("Set lend manager", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const [mockWeeklyRepayment, mockRepaidAmount] = [0, 0];
      const MockLendingManager = await hre.ethers.getContractFactory("MockLendingManager");
      const mockLendingManager = await MockLendingManager.deploy(await wbtc.getAddress(), mockWeeklyRepayment, mockRepaidAmount);

      const mockWant = await mockLendingManager.mockWant();
      expect(await mockLendingManager.want()).to.equal(mockWant);

      const zeroAddress = "0x0000000000000000000000000000000000000000";

      expect(await wooppv2.lendManagers(await mockLendingManager.want())).to.equal(zeroAddress);
      await wooppv2.connect(owner).setLendManager(await mockLendingManager.getAddress());
      expect(await wooppv2.lendManagers(await mockLendingManager.want())).to.equal(await mockLendingManager.getAddress());

      await expect(
        wooppv2.connect(admin).setLendManager(await mockLendingManager.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(admin.address);

      await expect(
        wooppv2.connect(gasSetter).setLendManager(await mockLendingManager.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(gasSetter.address);

      await expect(
        wooppv2.connect(pauser).setLendManager(await mockLendingManager.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(pauser.address);

      await expect(
        wooppv2.connect(user).setLendManager(await mockLendingManager.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(user.address);
    });

    it("Migrate to new pool", async function () {
      const { wbtc, usdc, wooraclev2_2, wooppv2, WooPPV2, owner, admin, gasSetter, pauser, feeRecipient, user } = await loadFixture(deployWooPPV2Fixture);

      const newPool = await upgrades.deployProxy(WooPPV2, [owner.address, await usdc.getAddress(), await wooraclev2_2.getAddress(), feeRecipient.address]);
      await newPool.waitForDeployment();

      expect(await newPool.getAddress()).to.not.equal(await wooppv2.getAddress());
      expect(
        await upgrades.erc1967.getImplementationAddress(await newPool.getAddress())
      ).to.equal(
        await upgrades.erc1967.getImplementationAddress(await wooppv2.getAddress())
      );

      await newPool.connect(owner).setUserPermission(await wooppv2.getAddress(), true, false, false); // Calling deposit permission required

      await wooppv2.connect(owner).migrateToNewPool(await wbtc.getAddress(), await newPool.getAddress());

      await expect(
        wooppv2.connect(admin).migrateToNewPool(await wbtc.getAddress(), await newPool.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(admin.address);

      await expect(
        wooppv2.connect(gasSetter).migrateToNewPool(await wbtc.getAddress(), await newPool.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(gasSetter.address);

      await expect(
        wooppv2.connect(pauser).migrateToNewPool(await wbtc.getAddress(), await newPool.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(pauser.address);

      await expect(
        wooppv2.connect(user).migrateToNewPool(await wbtc.getAddress(), await newPool.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(user.address);
    });

    it("In case token got stuck", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      await wooppv2.connect(owner).inCaseTokenGotStuck(await wbtc.getAddress());

      await expect(
        wooppv2.connect(admin).inCaseTokenGotStuck(await wbtc.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(admin.address);

      await expect(
        wooppv2.connect(gasSetter).inCaseTokenGotStuck(await wbtc.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(gasSetter.address);

      await expect(
        wooppv2.connect(pauser).inCaseTokenGotStuck(await wbtc.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(pauser.address);

      await expect(
        wooppv2.connect(user).inCaseTokenGotStuck(await wbtc.getAddress())
      ).to.be.revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
      .withArgs(user.address);
    });

    it("Set wooracle", async function () {
      const { usdc, wooraclev2_2, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const WooracleV2_2 = await hre.ethers.getContractFactory("WooracleV2_2");
      const postWooracle = await WooracleV2_2.deploy(owner);
      const usdcCLOracle = await wooraclev2_2.clOracles(await usdc.getAddress());
      await postWooracle.setQuoteToken(await usdc.getAddress(), usdcCLOracle.oracle);
      expect(await wooraclev2_2.quoteToken()).to.equal(await usdc.getAddress());
      
      const prevWooracle = await wooppv2.wooracle();

      await wooppv2.connect(owner).setWooracle(postWooracle);
      expect(await wooppv2.wooracle()).to.equal(postWooracle);
      await wooppv2.connect(owner).setWooracle(prevWooracle);

      expect(await wooppv2.wooracle()).to.equal(prevWooracle);
      await wooppv2.connect(admin).setWooracle(postWooracle);
      expect(await wooppv2.wooracle()).to.equal(postWooracle);
      await wooppv2.connect(admin).setWooracle(prevWooracle);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect(await wooppv2.wooracle()).to.equal(prevWooracle);
      // await expect(
      //   wooppv2.connect(gasSetter).setWooracle(mockWooracle)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect(await wooppv2.wooracle()).to.equal(prevWooracle);
      // await expect(
      //   wooppv2.connect(pauser).setWooracle(mockWooracle)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect(await wooppv2.wooracle()).to.equal(prevWooracle);
      // await expect(
      //   wooppv2.connect(user).setWooracle(mockWooracle)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Set fee addr", async function () {
      const { wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const mockFeeRecipient = user.address;
      const prevFeeRecipient = await wooppv2.feeAddr();
      
      await wooppv2.connect(owner).setFeeAddr(mockFeeRecipient);
      expect(await wooppv2.feeAddr()).to.equal(mockFeeRecipient);
      await wooppv2.connect(owner).setFeeAddr(prevFeeRecipient);

      expect(await wooppv2.feeAddr()).to.equal(prevFeeRecipient);
      await wooppv2.connect(admin).setFeeAddr(mockFeeRecipient);
      expect(await wooppv2.feeAddr()).to.equal(mockFeeRecipient);
      await wooppv2.connect(admin).setFeeAddr(prevFeeRecipient);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect(await wooppv2.feeAddr()).to.equal(prevFeeRecipient);
      // await expect(
      //   wooppv2.connect(gasSetter).setFeeAddr(mockFeeRecipient)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect(await wooppv2.feeAddr()).to.equal(prevFeeRecipient);
      // await expect(
      //   wooppv2.connect(pauser).setFeeAddr(mockFeeRecipient)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect(await wooppv2.feeAddr()).to.equal(prevFeeRecipient);
      // await expect(
      //   wooppv2.connect(user).setFeeAddr(mockFeeRecipient)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Set fee rate", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const mockFeeRate = 30;
      const prevFeeRate = (await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate;

      await wooppv2.connect(owner).setFeeRate(await wbtc.getAddress(), mockFeeRate);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(mockFeeRate);
      await wooppv2.connect(owner).setFeeRate(await wbtc.getAddress(), prevFeeRate);

      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      await wooppv2.connect(admin).setFeeRate(await wbtc.getAddress(), mockFeeRate);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(mockFeeRate);
      await wooppv2.connect(admin).setFeeRate(await wbtc.getAddress(), prevFeeRate);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      // await expect(
      //   wooppv2.connect(gasSetter).setFeeRate(await wbtc.getAddress(), mockFeeRate)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      // await expect(
      //   wooppv2.connect(pauser).setFeeRate(await wbtc.getAddress(), mockFeeRate)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      // await expect(
      //   wooppv2.connect(user).setFeeRate(await wbtc.getAddress(), mockFeeRate)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Set max gamma", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const mockMaxGamma = 1;
      const prevMaxGamma = (await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma;

      await wooppv2.connect(owner).setMaxGamma(await wbtc.getAddress(), mockMaxGamma);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(mockMaxGamma);
      await wooppv2.connect(owner).setMaxGamma(await wbtc.getAddress(), prevMaxGamma);

      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      await wooppv2.connect(admin).setMaxGamma(await wbtc.getAddress(), mockMaxGamma);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(mockMaxGamma);
      await wooppv2.connect(admin).setMaxGamma(await wbtc.getAddress(), prevMaxGamma);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      // await expect(
      //   wooppv2.connect(gasSetter).setMaxGamma(await wbtc.getAddress(), mockMaxGamma)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      // await expect(
      //   wooppv2.connect(pauser).setMaxGamma(await wbtc.getAddress(), mockMaxGamma)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      // await expect(
      //   wooppv2.connect(user).setMaxGamma(await wbtc.getAddress(), mockMaxGamma)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Set max notional swap", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const mockMaxNotionalSwap = 1;
      const prevMaxNotionalSwap = (await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap;

      await wooppv2.connect(owner).setMaxNotionalSwap(await wbtc.getAddress(), mockMaxNotionalSwap);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(mockMaxNotionalSwap);
      await wooppv2.connect(owner).setMaxNotionalSwap(await wbtc.getAddress(), prevMaxNotionalSwap);

      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      await wooppv2.connect(admin).setMaxNotionalSwap(await wbtc.getAddress(), mockMaxNotionalSwap);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(mockMaxNotionalSwap);
      await wooppv2.connect(admin).setMaxNotionalSwap(await wbtc.getAddress(), prevMaxNotionalSwap);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      // await expect(
      //   wooppv2.connect(gasSetter).setMaxNotionalSwap(await wbtc.getAddress(), mockMaxNotionalSwap)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      // await expect(
      //   wooppv2.connect(pauser).setMaxNotionalSwap(await wbtc.getAddress(), mockMaxNotionalSwap)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      // await expect(
      //   wooppv2.connect(user).setMaxNotionalSwap(await wbtc.getAddress(), mockMaxNotionalSwap)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Set cap bal", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const mockCapBal = 1;
      const prevCapBal = (await wooppv2.tokenInfos(await wbtc.getAddress())).capBal;

      await wooppv2.connect(owner).setCapBal(await wbtc.getAddress(), mockCapBal);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(mockCapBal);
      await wooppv2.connect(owner).setCapBal(await wbtc.getAddress(), prevCapBal);

      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      await wooppv2.connect(admin).setCapBal(await wbtc.getAddress(), mockCapBal);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(mockCapBal);
      await wooppv2.connect(admin).setCapBal(await wbtc.getAddress(), prevCapBal);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      // await expect(
      //   wooppv2.connect(gasSetter).setCapBal(await wbtc.getAddress(), mockCapBal)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      // await expect(
      //   wooppv2.connect(pauser).setCapBal(await wbtc.getAddress(), mockCapBal)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      // await expect(
      //   wooppv2.connect(user).setCapBal(await wbtc.getAddress(), mockCapBal)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Set token info", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const [mockFeeRate, mockMaxGamma, mockMaxNotionalSwap, mockCapBal] = [1,1,1,1];
      const prevFeeRate = (await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate;
      const prevMaxGamma = (await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma;
      const prevMaxNotionalSwap = (await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap;
      const prevCapBal = (await wooppv2.tokenInfos(await wbtc.getAddress())).capBal;

      await wooppv2.connect(owner).setTokenInfo(await wbtc.getAddress(), mockFeeRate, mockMaxGamma, mockMaxNotionalSwap, mockCapBal);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(mockFeeRate);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(mockMaxGamma);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(mockMaxNotionalSwap);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(mockCapBal);
      await wooppv2.connect(owner).setTokenInfo(await wbtc.getAddress(), prevFeeRate, prevMaxGamma, prevMaxNotionalSwap, prevCapBal);

      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      await wooppv2.connect(admin).setTokenInfo(await wbtc.getAddress(), mockFeeRate, mockMaxGamma, mockMaxNotionalSwap, mockCapBal);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(mockFeeRate);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(mockMaxGamma);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(mockMaxNotionalSwap);
      expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(mockCapBal);
      await wooppv2.connect(admin).setTokenInfo(await wbtc.getAddress(), prevFeeRate, prevMaxGamma, prevMaxNotionalSwap, prevCapBal);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      // await expect(
      //   wooppv2.connect(gasSetter).setTokenInfo(await wbtc.getAddress(), mockFeeRate, mockMaxGamma, mockMaxNotionalSwap, mockCapBal)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      // await expect(
      //   wooppv2.connect(pauser).setTokenInfo(await wbtc.getAddress(), mockFeeRate, mockMaxGamma, mockMaxNotionalSwap, mockCapBal)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).feeRate).to.equal(prevFeeRate);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxGamma).to.equal(prevMaxGamma);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).maxNotionalSwap).to.equal(prevMaxNotionalSwap);
      // expect((await wooppv2.tokenInfos(await wbtc.getAddress())).capBal).to.equal(prevCapBal);
      // await expect(
      //   wooppv2.connect(user).setTokenInfo(await wbtc.getAddress(), mockFeeRate, mockMaxGamma, mockMaxNotionalSwap, mockCapBal)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Calling pause and unpause", async function () {
      const { wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.paused()).to.eq(false);
      await wooppv2.connect(owner).pause();
      expect(await wooppv2.paused()).to.eq(true);
      await wooppv2.connect(owner).unpause();

      expect(await wooppv2.paused()).to.eq(false);
      await wooppv2.connect(admin).pause();
      expect(await wooppv2.paused()).to.eq(true);
      await wooppv2.connect(admin).unpause();

      expect(await wooppv2.paused()).to.eq(false);
      await expect(
        wooppv2.connect(gasSetter).pause()
      ).to.be.revertedWithCustomError(wooppv2, "NotPauser");
      await wooppv2.connect(owner).pause();
      expect(await wooppv2.paused()).to.eq(true);
      await expect(
        wooppv2.connect(gasSetter).unpause()
      ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      await wooppv2.connect(owner).unpause();

      expect(await wooppv2.paused()).to.eq(false);
      await wooppv2.connect(pauser).pause();
      expect(await wooppv2.paused()).to.eq(true);
      await expect(
        wooppv2.connect(pauser).unpause()
      ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      await wooppv2.connect(owner).unpause();

      expect(await wooppv2.paused()).to.eq(false);
      await expect(
        wooppv2.connect(user).pause()
      ).to.be.revertedWithCustomError(wooppv2, "NotPauser");
      await wooppv2.connect(owner).pause();
      expect(await wooppv2.paused()).to.eq(true);
      await expect(
        wooppv2.connect(user).unpause()
      ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      await wooppv2.connect(owner).unpause();
    });

    it("Set user permission", async function () {
      const { wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const [mockFlagAdmin, mockFlagGasSetter, mockFlagPauser] = [true, true, true];
      const prevFlagAdmin = (await wooppv2.userPermissions(user.address)).isAdmin;
      const prevFlagGasSetter = (await wooppv2.userPermissions(user.address)).isGasSetter;
      const prevFlagPauser = (await wooppv2.userPermissions(user.address)).isPauser;

      await wooppv2.connect(owner).setUserPermission(user.address, mockFlagAdmin, mockFlagGasSetter, mockFlagPauser);
      expect((await wooppv2.userPermissions(user.address)).isAdmin).to.equal(mockFlagAdmin);
      expect((await wooppv2.userPermissions(user.address)).isGasSetter).to.equal(mockFlagGasSetter);
      expect((await wooppv2.userPermissions(user.address)).isPauser).to.equal(mockFlagPauser);
      await wooppv2.connect(owner).setUserPermission(user.address, prevFlagAdmin, prevFlagGasSetter, prevFlagPauser);

      expect((await wooppv2.userPermissions(user.address)).isAdmin).to.equal(prevFlagAdmin);
      expect((await wooppv2.userPermissions(user.address)).isGasSetter).to.equal(prevFlagGasSetter);
      expect((await wooppv2.userPermissions(user.address)).isPauser).to.equal(prevFlagPauser);
      await wooppv2.connect(admin).setUserPermission(user.address, mockFlagAdmin, mockFlagGasSetter, mockFlagPauser);
      expect((await wooppv2.userPermissions(user.address)).isAdmin).to.equal(mockFlagAdmin);
      expect((await wooppv2.userPermissions(user.address)).isGasSetter).to.equal(mockFlagGasSetter);
      expect((await wooppv2.userPermissions(user.address)).isPauser).to.equal(mockFlagPauser);
      await wooppv2.connect(admin).setUserPermission(user.address, prevFlagAdmin, prevFlagGasSetter, prevFlagPauser);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect((await wooppv2.userPermissions(user.address)).isAdmin).to.equal(prevFlagAdmin);
      // expect((await wooppv2.userPermissions(user.address)).isGasSetter).to.equal(prevFlagGasSetter);
      // expect((await wooppv2.userPermissions(user.address)).isPauser).to.equal(prevFlagPauser);
      // await expect(
      //   wooppv2.connect(gasSetter).setUserPermission(user.address, mockFlagAdmin, mockFlagGasSetter, mockFlagPauser)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.userPermissions(user.address)).isAdmin).to.equal(prevFlagAdmin);
      // expect((await wooppv2.userPermissions(user.address)).isGasSetter).to.equal(prevFlagGasSetter);
      // expect((await wooppv2.userPermissions(user.address)).isPauser).to.equal(prevFlagPauser);
      // await expect(
      //   wooppv2.connect(pauser).setUserPermission(user.address, mockFlagAdmin, mockFlagGasSetter, mockFlagPauser)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect((await wooppv2.userPermissions(user.address)).isAdmin).to.equal(prevFlagAdmin);
      // expect((await wooppv2.userPermissions(user.address)).isGasSetter).to.equal(prevFlagGasSetter);
      // expect((await wooppv2.userPermissions(user.address)).isPauser).to.equal(prevFlagPauser);
      // await expect(
      //   wooppv2.connect(user).setUserPermission(user.address, mockFlagAdmin, mockFlagGasSetter, mockFlagPauser)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Set max gas price", async function () {
      const { wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const feeData = await ethers.provider.getFeeData();
      const mockMaxGasPrice = (feeData.maxFeePerGas !== null ? feeData.maxFeePerGas : feeData.gasPrice) * BigInt("10");
      const prevMaxGasPrice = await wooppv2.maxGasPrice();
      await wooppv2.connect(owner).setMaxGasPrice(mockMaxGasPrice);
      expect(await wooppv2.maxGasPrice()).to.equal(mockMaxGasPrice);
      await wooppv2.connect(owner).setMaxGasPrice(prevMaxGasPrice);

      expect(await wooppv2.maxGasPrice()).to.equal(prevMaxGasPrice);
      await wooppv2.connect(admin).setMaxGasPrice(mockMaxGasPrice);
      expect(await wooppv2.maxGasPrice()).to.equal(mockMaxGasPrice);
      await wooppv2.connect(owner).setMaxGasPrice(prevMaxGasPrice);

      expect(await wooppv2.maxGasPrice()).to.equal(prevMaxGasPrice);
      await wooppv2.connect(gasSetter).setMaxGasPrice(mockMaxGasPrice);
      expect(await wooppv2.maxGasPrice()).to.equal(mockMaxGasPrice);
      await wooppv2.connect(gasSetter).setMaxGasPrice(prevMaxGasPrice);

      expect(await wooppv2.maxGasPrice()).to.equal(prevMaxGasPrice);
      await expect(
        wooppv2.connect(pauser).setMaxGasPrice(mockMaxGasPrice)
      ).to.be.revertedWithCustomError(wooppv2, "NotGasSetter");

      expect(await wooppv2.maxGasPrice()).to.equal(prevMaxGasPrice);
      await expect(
        wooppv2.connect(user).setMaxGasPrice(mockMaxGasPrice)
      ).to.be.revertedWithCustomError(wooppv2, "NotGasSetter");
    });

    it("Set blacklist", async function () {
      const { wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.blacklist(user.address)).to.eq(false);
      await wooppv2.connect(owner).setBlacklist(user.address, true);
      expect(await wooppv2.blacklist(user.address)).to.eq(true);
      await wooppv2.connect(owner).setBlacklist(user.address, false);

      expect(await wooppv2.blacklist(user.address)).to.eq(false);
      await wooppv2.connect(admin).setBlacklist(user.address, true);
      expect(await wooppv2.blacklist(user.address)).to.eq(true);
      await wooppv2.connect(admin).setBlacklist(user.address, false);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // expect(await wooppv2.blacklist(user.address)).to.eq(false);
      // await expect(
      //   wooppv2.connect(gasSetter).setBlacklist(user.address, true)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect(await wooppv2.blacklist(user.address)).to.eq(false);
      // await expect(
      //   wooppv2.connect(pauser).setBlacklist(user.address, true)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // expect(await wooppv2.blacklist(user.address)).to.eq(false);
      // await expect(
      //   wooppv2.connect(user).setBlacklist(user.address, true)
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Deposit", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();

      const depositWBTCAmount = "1";

      await wbtc.connect(owner).mint(ethers.parseUnits(depositWBTCAmount, wbtcDecimals));

      let prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      await wbtc.connect(owner).approve(await wooppv2.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals));
      await wooppv2.connect(owner).deposit(await wbtc.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals));
      let postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(ethers.parseUnits(depositWBTCAmount, wbtcDecimals));

      prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      await wbtc.connect(admin).approve(await wooppv2.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals));
      await wooppv2.connect(admin).deposit(await wbtc.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals));
      postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(ethers.parseUnits(depositWBTCAmount, wbtcDecimals));

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // await wbtc.connect(gasSetter).approve(await wooppv2.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals));
      // await expect(
      //   wooppv2.connect(gasSetter).deposit(await wbtc.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // await wbtc.connect(pauser).approve(await wooppv2.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals));
      // await expect(
      //   wooppv2.connect(pauser).deposit(await wbtc.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // await wbtc.connect(user).approve(await wooppv2.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals));
      // await expect(
      //   wooppv2.connect(user).deposit(await wbtc.getAddress(), ethers.parseUnits(depositWBTCAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(0);
    });

    it("Deposit all", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();

      const depositWBTCAmount = "1";

      await wbtc.connect(owner).mint(ethers.parseUnits(depositWBTCAmount, wbtcDecimals));

      let prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      const ownerWBTC = await wbtc.balanceOf(owner.address);
      await wbtc.connect(owner).approve(await wooppv2.getAddress(), ownerWBTC);
      await wooppv2.connect(owner).depositAll(await wbtc.getAddress());
      let postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(ownerWBTC);

      prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      const adminWBTC = await wbtc.balanceOf(admin.address);
      await wbtc.connect(admin).approve(await wooppv2.getAddress(), adminWBTC);
      await wooppv2.connect(admin).depositAll(await wbtc.getAddress());
      postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(adminWBTC);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // const gasSetterWBTC = await wbtc.balanceOf(gasSetter.address);
      // await wbtc.connect(gasSetter).approve(await wooppv2.getAddress(), gasSetterWBTC);
      // await expect(
      //   wooppv2.connect(gasSetter).depositAll(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // const pauserWBTC = await wbtc.balanceOf(pauser.address);
      // await wbtc.connect(pauser).approve(await wooppv2.getAddress(), pauserWBTC);
      // await expect(
      //   wooppv2.connect(pauser).depositAll(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // const userWBTC = await wbtc.balanceOf(user.address);
      // await wbtc.connect(user).approve(await wooppv2.getAddress(), userWBTC);
      // await expect(
      //   wooppv2.connect(user).depositAll(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(postWBTCPoolSize - prevWBTCPoolSize).to.equal(0);
    });

    it("Repay weekly lending", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const [mockWeeklyRepayment, mockRepaidAmount] = [0, 0];
      const MockLendingManager = await hre.ethers.getContractFactory("MockLendingManager");
      const mockLendingManager = await MockLendingManager.deploy(await wbtc.getAddress(), mockWeeklyRepayment, mockRepaidAmount);

      await wooppv2.connect(owner).setLendManager(await mockLendingManager.getAddress());
      expect(await wooppv2.lendManagers(await wbtc.getAddress())).to.equal(await mockLendingManager.getAddress());

      await wooppv2.connect(owner).repayWeeklyLending(await wbtc.getAddress());
      await wooppv2.connect(admin).repayWeeklyLending(await wbtc.getAddress());

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // await expect(
      //   wooppv2.connect(gasSetter).repayWeeklyLending(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // await expect(
      //   wooppv2.connect(pauser).repayWeeklyLending(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // await expect(
      //   wooppv2.connect(user).repayWeeklyLending(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Repay principal", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const [mockWeeklyRepayment, mockRepaidAmount] = [0, 0];
      const MockLendingManager = await hre.ethers.getContractFactory("MockLendingManager");
      const mockLendingManager = await MockLendingManager.deploy(await wbtc.getAddress(), mockWeeklyRepayment, mockRepaidAmount);

      await wooppv2.connect(owner).setLendManager(await mockLendingManager.getAddress());
      expect(await wooppv2.lendManagers(await wbtc.getAddress())).to.equal(await mockLendingManager.getAddress());

      const wbtcDecimals = await wbtc.decimals();
      const mockPrincipalAmount = "1";

      await wooppv2.connect(owner).repayPrincipal(await wbtc.getAddress(), ethers.parseUnits(mockPrincipalAmount, wbtcDecimals));
      await wooppv2.connect(admin).repayPrincipal(await wbtc.getAddress(), ethers.parseUnits(mockPrincipalAmount, wbtcDecimals));

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // await expect(
      //   wooppv2.connect(gasSetter).repayPrincipal(await wbtc.getAddress(), ethers.parseUnits(mockPrincipalAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // await expect(
      //   wooppv2.connect(pauser).repayPrincipal(await wbtc.getAddress(), ethers.parseUnits(mockPrincipalAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // await expect(
      //   wooppv2.connect(user).repayPrincipal(await wbtc.getAddress(), ethers.parseUnits(mockPrincipalAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Repay legacy", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const [mockWeeklyRepayment, mockRepaidAmount] = [0, 0];
      const MockLendingManager = await hre.ethers.getContractFactory("MockLendingManager");
      const mockLendingManager = await MockLendingManager.deploy(await wbtc.getAddress(), mockWeeklyRepayment, mockRepaidAmount);

      await wooppv2.connect(owner).setLendManager(await mockLendingManager.getAddress());
      expect(await wooppv2.lendManagers(await wbtc.getAddress())).to.equal(await mockLendingManager.getAddress());

      const wbtcDecimals = await wbtc.decimals();
      const mockAmount = "1";

      await wooppv2.connect(owner).repayLegacy(await wbtc.getAddress(), ethers.parseUnits(mockAmount, wbtcDecimals));
      await wooppv2.connect(admin).repayLegacy(await wbtc.getAddress(), ethers.parseUnits(mockAmount, wbtcDecimals));

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // await expect(
      //   wooppv2.connect(gasSetter).repayLegacy(await wbtc.getAddress(), ethers.parseUnits(mockAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // await expect(
      //   wooppv2.connect(pauser).repayLegacy(await wbtc.getAddress(), ethers.parseUnits(mockAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");

      // await expect(
      //   wooppv2.connect(user).repayLegacy(await wbtc.getAddress(), ethers.parseUnits(mockAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
    });

    it("Withdraw", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      const wbtcDecimals = await wbtc.decimals();

      const withdrawWBTCAmount = "1";

      let prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      await wooppv2.connect(owner).withdraw(await wbtc.getAddress(), ethers.parseUnits(withdrawWBTCAmount, wbtcDecimals));
      let postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(ethers.parseUnits(withdrawWBTCAmount, wbtcDecimals));

      prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      await wooppv2.connect(admin).withdraw(await wbtc.getAddress(), ethers.parseUnits(withdrawWBTCAmount, wbtcDecimals));
      postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(ethers.parseUnits(withdrawWBTCAmount, wbtcDecimals));

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // await expect(
      //   wooppv2.connect(gasSetter).withdraw(await wbtc.getAddress(), ethers.parseUnits(withdrawWBTCAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // await expect(
      //   wooppv2.connect(pauser).withdraw(await wbtc.getAddress(), ethers.parseUnits(withdrawWBTCAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // await expect(
      //   wooppv2.connect(user).withdraw(await wbtc.getAddress(), ethers.parseUnits(withdrawWBTCAmount, wbtcDecimals))
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(0);
    });
    
    it("Withdraw all", async function () {
      const { wbtc, wooppv2, owner, admin, gasSetter, pauser, user } = await loadFixture(deployWooPPV2Fixture);

      let prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      let prevOwnerWBTC = await wbtc.balanceOf(owner.address);
      await wooppv2.connect(owner).withdrawAll(await wbtc.getAddress());
      let postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      let postOwnerWBTC = await wbtc.balanceOf(owner.address);
      expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(prevWBTCPoolSize);
      expect(postOwnerWBTC - prevOwnerWBTC).to.equal(prevWBTCPoolSize);

      await wbtc.connect(owner).approve(await wooppv2.getAddress(), prevWBTCPoolSize);
      await wooppv2.connect(owner).deposit(await wbtc.getAddress(), prevWBTCPoolSize);
      expect(await wooppv2.poolSize(await wbtc.getAddress())).to.equal(prevWBTCPoolSize);

      prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      prevOwnerWBTC = await wbtc.balanceOf(owner.address);
      await wooppv2.connect(admin).withdrawAll(await wbtc.getAddress());
      postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      postOwnerWBTC = await wbtc.balanceOf(owner.address);
      expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(prevWBTCPoolSize);
      expect(postOwnerWBTC - prevOwnerWBTC).to.equal(prevWBTCPoolSize);

      await wbtc.connect(owner).approve(await wooppv2.getAddress(), prevWBTCPoolSize);
      await wooppv2.connect(owner).deposit(await wbtc.getAddress(), prevWBTCPoolSize);
      expect(await wooppv2.poolSize(await wbtc.getAddress())).to.equal(prevWBTCPoolSize);

      // That code is commented out because of the Hardhat issue: https://github.com/NomicFoundation/hardhat/issues/2227
      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // prevOwnerWBTC = await wbtc.balanceOf(owner.address);
      // await expect(
      //   wooppv2.connect(gasSetter).withdrawAll(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // postOwnerWBTC = await wbtc.balanceOf(owner.address);
      // expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(0);
      // expect(postOwnerWBTC - prevOwnerWBTC).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // prevOwnerWBTC = await wbtc.balanceOf(owner.address);
      // await expect(
      //   wooppv2.connect(pauser).withdrawAll(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // postOwnerWBTC = await wbtc.balanceOf(owner.address);
      // expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(0);
      // expect(postOwnerWBTC - prevOwnerWBTC).to.equal(0);

      // prevWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // prevOwnerWBTC = await wbtc.balanceOf(owner.address);
      // await expect(
      //   wooppv2.connect(user).withdrawAll(await wbtc.getAddress())
      // ).to.be.revertedWithCustomError(wooppv2, "NotAdmin");
      // postWBTCPoolSize = await wooppv2.poolSize(await wbtc.getAddress());
      // postOwnerWBTC = await wbtc.balanceOf(owner.address);
      // expect(prevWBTCPoolSize - postWBTCPoolSize).to.equal(0);
      // expect(postOwnerWBTC - prevOwnerWBTC).to.equal(0);
    });
  });

});
