import { ethers, run, upgrades } from "hardhat";

const contractName = "ORDERBuyback";

const eth = "0x0000000000000000000000000000000000000000";

const owner = "";  // TODO
// ----- BNB Chain Only -----
const weth = "0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c";
const usdc = "0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d";
const order = "0x4E200fE2f3eFb977d5fd9c430A41531FB04d97B8";
const universalRouter = "0xd9C500DfF816a1Da21A48A732d3498Bf09dc9AEB";
const permit2 = "0x31c2F6fcFf4F8759b3Bd5Bf0e1084A055615c768";
// ----- BNB Chain Only -----
const recipient = "";  // TODO

async function main() {
  const factory = await ethers.getContractFactory(contractName);
  const params = [owner, weth, usdc, order, universalRouter, permit2, recipient];
  const proxy = await upgrades.deployProxy(factory, params);
  await proxy.waitForDeployment();
  console.log("Proxy:", await proxy.getAddress());

  // await new Promise((resolve) => setTimeout(resolve, 10000));
  // try {
  //   await run("verify:verify", {
  //     address: await proxy.getAddress(),
  //     constructorArguments: [],
  //   });
  // } catch (e) {
  //   if (typeof e === "string") {
  //     console.log(e);
  //   } else if (e instanceof Error) {
  //     console.log(e.message);
  //   }
  // }
}

main().catch((error) => {
    console.error(error);
    process.exitCode = 1;
});
