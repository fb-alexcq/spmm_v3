import {
  loadFixture,
} from "@nomicfoundation/hardhat-toolbox/network-helpers";
import { expect } from "chai";
import hre, { upgrades } from "hardhat";

describe("WooPPV2UserPermission", function () {
  async function deployWooPPV2Fixture() {
    const [owner, admin, gasSetter, pauser, fakeQuoteToken, fakeWooracle, fakeFeeRecipient, fakeLendManager] = await hre.ethers.getSigners();

      const WooPPV2 = await hre.ethers.getContractFactory("WooPPV2");
    //   const questTokenRewardManager = await QuestTokenRewardManager.deploy(owner);
    const wooppv2 = await upgrades.deployProxy(WooPPV2, [owner.address, fakeQuoteToken.address, fakeWooracle.address, fakeFeeRecipient.address]);
    await wooppv2.waitForDeployment();
    console.log("WooPPV2 Proxy:", await wooppv2.getAddress());
    console.log("WooPPV2 Implementation:", await upgrades.erc1967.getImplementationAddress(await wooppv2.getAddress()));

    await wooppv2.setUserPermission(admin, true, false, false);
    expect((await wooppv2.userPermissions(admin.address)).isAdmin).to.eq(true);
    expect((await wooppv2.userPermissions(admin.address)).isGasSetter).to.eq(false);
    expect((await wooppv2.userPermissions(admin.address)).isPauser).to.eq(false);

    await wooppv2.setUserPermission(gasSetter, false, true, false);
    expect((await wooppv2.userPermissions(gasSetter.address)).isAdmin).to.eq(false);
    expect((await wooppv2.userPermissions(gasSetter.address)).isGasSetter).to.eq(true);
    expect((await wooppv2.userPermissions(gasSetter.address)).isPauser).to.eq(false);

    await wooppv2.setUserPermission(pauser, false, false, true);
    expect((await wooppv2.userPermissions(pauser.address)).isAdmin).to.eq(false);
    expect((await wooppv2.userPermissions(pauser.address)).isGasSetter).to.eq(false);
    expect((await wooppv2.userPermissions(pauser.address)).isPauser).to.eq(true);

    return { wooppv2, owner, admin, gasSetter, pauser, fakeLendManager };
  }

  describe("Deployment", function () {
    it("Should set the right owner", async function () {
      const { wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.owner()).to.equal(owner.address);
    });
  });

  describe("Owner Operations", function () {
    it("Should be able to withdraw stuck token", async function () {
      const { wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      await wooppv2.connect(owner).inCaseTokenGotStuck(nativeToken);
    });

    it("Should be able to set token fee rate", async function () {
      const { wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(0);
      await wooppv2.connect(owner).setFeeRate(nativeToken, 25);
      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(25);
    });

    it("Should be able to set max gas price", async function () {
      const { wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.maxGasPrice()).to.eq(0);
      await wooppv2.connect(owner).setMaxGasPrice(10);
      expect(await wooppv2.maxGasPrice()).to.eq(10);
    });

    it("Should be able to pause", async function () {
      const { wooppv2, owner } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.paused()).to.eq(false);
      await wooppv2.connect(owner).pause();
      expect(await wooppv2.paused()).to.eq(true);
    });
  });

  describe("Admin Operations", function () {
    it("Should not be able to withdraw stuck token", async function () {
      const { wooppv2, admin } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      await expect(wooppv2.connect(admin).inCaseTokenGotStuck(nativeToken))
        .to.be
        .revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
        .withArgs(admin.address);
    });

    it("Should be able to set token fee rate", async function () {
      const { wooppv2, admin } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(0);
      await wooppv2.connect(admin).setFeeRate(nativeToken, 25);
      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(25);
    });

    it("Should be able to set max gas price", async function () {
      const { wooppv2, admin } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.maxGasPrice()).to.eq(0);
      await wooppv2.connect(admin).setMaxGasPrice(10);
      expect(await wooppv2.maxGasPrice()).to.eq(10);
    });

    it("Should be able to pause", async function () {
      const { wooppv2, admin } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.paused()).to.eq(false);
      await wooppv2.connect(admin).pause();
      expect(await wooppv2.paused()).to.eq(true);
    });
  });

  describe("GasSetter Operations", function () {
    it("Should not be able to withdraw stuck token", async function () {
      const { wooppv2, gasSetter } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      await expect(wooppv2.connect(gasSetter).inCaseTokenGotStuck(nativeToken))
        .to.be
        .revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
        .withArgs(gasSetter.address);
    });

    it("Should not be able to set token fee rate", async function () {
      const { wooppv2, gasSetter } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(0);
      await expect(wooppv2.connect(gasSetter).setFeeRate(nativeToken, 25))
        .to.be.revertedWith("WooPPV2: !admin");
      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(0);
    });

    it("Should be able to set max gas price", async function () {
      const { wooppv2, gasSetter } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.maxGasPrice()).to.eq(0);
      await wooppv2.connect(gasSetter).setMaxGasPrice(10);
      expect(await wooppv2.maxGasPrice()).to.eq(10);
    });

    it("Should not be able to pause", async function () {
      const { wooppv2, gasSetter } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.paused()).to.eq(false);
      await expect(wooppv2.connect(gasSetter).pause())
        .to.be.revertedWith("WooPPV2: !isPauser");
      expect(await wooppv2.paused()).to.eq(false);
    });
  });

  describe("Pauser Operations", function () {
    it("Should not be able to withdraw stuck token", async function () {
      const { wooppv2, pauser } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      await expect(wooppv2.connect(pauser).inCaseTokenGotStuck(nativeToken))
        .to.be
        .revertedWithCustomError(wooppv2, "OwnableUnauthorizedAccount")
        .withArgs(pauser.address);
    });

    it("Should not be able to set token fee rate", async function () {
      const { wooppv2, pauser } = await loadFixture(deployWooPPV2Fixture);

      const nativeToken = "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE";

      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(0);
      await expect(wooppv2.connect(pauser).setFeeRate(nativeToken, 25))
        .to.be.revertedWith("WooPPV2: !admin");
      expect((await wooppv2.tokenInfos(nativeToken)).feeRate).to.eq(0);
    });

    it("Should not be able to set max gas price", async function () {
      const { wooppv2, pauser } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.maxGasPrice()).to.eq(0);
      await expect(wooppv2.connect(pauser).setMaxGasPrice(10))
        .to.be.revertedWith("WooPPV2: !gasSetter");
      expect(await wooppv2.maxGasPrice()).to.eq(0);
    });

    it("Should be able to pause", async function () {
      const { wooppv2, pauser } = await loadFixture(deployWooPPV2Fixture);

      expect(await wooppv2.paused()).to.eq(false);
      await wooppv2.connect(pauser).pause();
      expect(await wooppv2.paused()).to.eq(true);
    });
  });
  
});
