import {
  loadFixture,
} from "@nomicfoundation/hardhat-toolbox/network-helpers";
import { expect } from "chai";
import hre from "hardhat";

describe("QuestTokenRewardManager", function () {
  async function deployQuestTokenRewardManagerFixture() {
    const [owner, user] = await hre.ethers.getSigners();

    const QuestTokenRewardManager = await hre.ethers.getContractFactory("QuestTokenRewardManager");
    const questTokenRewardManager = await QuestTokenRewardManager.deploy(owner);

    await owner.sendTransaction({
      to: questTokenRewardManager.getAddress(),
      value: hre.ethers.parseEther("50"),
    });

    return { questTokenRewardManager, owner, user };
  }

  describe("Deployment", function () {
    it("Should set the right owner", async function () {
      const { questTokenRewardManager, owner } = await loadFixture(deployQuestTokenRewardManagerFixture);

      expect(await questTokenRewardManager.owner()).to.equal(owner.address);
    });
  });

  describe("Owner Operations", function () {
    it("Should add the right campaign", async function () {
      const { questTokenRewardManager, owner } = await loadFixture(deployQuestTokenRewardManagerFixture);

      const campaignId = 1;
      expect(await questTokenRewardManager.isActiveCampaign(campaignId)).to.equal(false);
      await questTokenRewardManager.connect(owner).addCampaign(campaignId);
      expect(await questTokenRewardManager.isActiveCampaign(campaignId)).to.equal(true);
    });

    it("Should remove the right campaign", async function () {
      const { questTokenRewardManager, owner } = await loadFixture(deployQuestTokenRewardManagerFixture);

      const campaignId = 1;
      expect(await questTokenRewardManager.isActiveCampaign(campaignId)).to.equal(false);
      await questTokenRewardManager.connect(owner).addCampaign(campaignId);
      expect(await questTokenRewardManager.isActiveCampaign(campaignId)).to.equal(true);

      await questTokenRewardManager.connect(owner).removeCampaign(campaignId);
      expect(await questTokenRewardManager.isActiveCampaign(campaignId)).to.equal(false);
    });

    it("Should add right users", async function () {
      const { questTokenRewardManager, owner, user } = await loadFixture(deployQuestTokenRewardManagerFixture);

      const campaignId = 1;
      await questTokenRewardManager.connect(owner).addCampaign(campaignId);

      const ethPlaceholder = await questTokenRewardManager.ETH_PLACEHOLDER();
      const users = [owner.address, user.address];
      const rewardAmounts = [hre.ethers.parseEther("1"), hre.ethers.parseEther("2")];
      for (const [_, u] of users.entries()) {
        let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, u);
        expect(claimableInfo[0]).to.equal(false);
        expect(claimableInfo[1]).to.equal(0);
      }

      await questTokenRewardManager.connect(owner).addUsers(campaignId, ethPlaceholder, users, rewardAmounts);
      for (const [i, u] of users.entries()) {
        let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, u);
        expect(claimableInfo[0]).to.equal(true);
        expect(claimableInfo[1]).to.equal(rewardAmounts[i]);
      }
    });

    it("Should remove right users", async function () {
      const { questTokenRewardManager, owner, user } = await loadFixture(deployQuestTokenRewardManagerFixture);

      const campaignId = 1;
      await questTokenRewardManager.connect(owner).addCampaign(campaignId);

      const ethPlaceholder = await questTokenRewardManager.ETH_PLACEHOLDER();
      const users = [owner.address, user.address];
      const rewardAmounts = [hre.ethers.parseEther("1"), hre.ethers.parseEther("2")];
      for (const [_, u] of users.entries()) {
        let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, u);
        expect(claimableInfo[0]).to.equal(false);
        expect(claimableInfo[1]).to.equal(0);
      }

      await questTokenRewardManager.connect(owner).addUsers(campaignId, ethPlaceholder, users, rewardAmounts);
      for (const [i, u] of users.entries()) {
        let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, u);
        expect(claimableInfo[0]).to.equal(true);
        expect(claimableInfo[1]).to.equal(rewardAmounts[i]);
      }

      let claimedInfo = await questTokenRewardManager.claimedInfo(campaignId, ethPlaceholder, user.address);
      expect(claimedInfo[0]).to.equal(false);
      expect(claimedInfo[1]).to.equal(0);
      await questTokenRewardManager.connect(owner)["claim(uint256,address,address)"](
        campaignId, ethPlaceholder, user.address
      );
      claimedInfo = await questTokenRewardManager.claimedInfo(campaignId, ethPlaceholder, user.address);
      expect(claimedInfo[0]).to.equal(true);
      expect(claimedInfo[1]).to.equal(hre.ethers.parseEther("2"));

      await questTokenRewardManager.connect(owner).removeUsers(campaignId, ethPlaceholder, users);
      for (const [_, u] of users.entries()) {
        let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, u);
        expect(claimableInfo[0]).to.equal(false);
        expect(claimableInfo[1]).to.equal(0);

        let claimedInfo = await questTokenRewardManager.claimedInfo(campaignId, ethPlaceholder, user.address);
        expect(claimedInfo[0]).to.equal(false);
        expect(claimedInfo[1]).to.equal(0);
      }
    });
  });

  describe("User Operations", function () {
    it("Should claim the right amount", async function () {
      const { questTokenRewardManager, owner, user } = await loadFixture(deployQuestTokenRewardManagerFixture);

      const campaignId = 1;
      await questTokenRewardManager.connect(owner).addCampaign(campaignId);

      const ethPlaceholder = await questTokenRewardManager.ETH_PLACEHOLDER();
      const users = [owner.address, user.address];
      const rewardAmounts = [hre.ethers.parseEther("1"), hre.ethers.parseEther("2")];
      for (const [_, u] of users.entries()) {
        let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, u);
        expect(claimableInfo[0]).to.equal(false);
        expect(claimableInfo[1]).to.equal(0);
      }

      await questTokenRewardManager.connect(owner).addUsers(campaignId, ethPlaceholder, users, rewardAmounts);
      for (const [i, u] of users.entries()) {
        let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, u);
        expect(claimableInfo[0]).to.equal(true);
        expect(claimableInfo[1]).to.equal(rewardAmounts[i]);
      }

      await questTokenRewardManager.connect(user)["claim(uint256,address)"](campaignId, ethPlaceholder);
      let claimableInfo = await questTokenRewardManager.claimableInfo(campaignId, ethPlaceholder, user.address);
      expect(claimableInfo[0]).to.equal(false);
      expect(claimableInfo[1]).to.equal(0);

      let claimedInfo = await questTokenRewardManager.claimedInfo(campaignId, ethPlaceholder, user.address);
      expect(claimedInfo[0]).to.equal(true);
      expect(claimedInfo[1]).to.equal(hre.ethers.parseEther("2"));
    });
  });
});
