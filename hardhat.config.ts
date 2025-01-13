import { HardhatUserConfig } from "hardhat/config";
import "@nomicfoundation/hardhat-toolbox";
import "@openzeppelin/hardhat-upgrades";
import "dotenv/config";

const accounts = process.env.DEPLOYER_PK !== undefined ? [process.env.DEPLOYER_PK] : [];

const config: HardhatUserConfig = {
  networks: {
    arbitrum: {
      url: "https://rpc.ankr.com/arbitrum",
      accounts: accounts,
    },
    base: {
      url: "https://mainnet.base.org",
      accounts: accounts,
    },
    sepolia: {
      url: "https://rpc.ankr.com/eth_sepolia",
      accounts: accounts,
    },
  },
  etherscan: {
    apiKey: {
      arbitrumOne: process.env.ARBISCAN_API_KEY !== undefined ? process.env.ARBISCAN_API_KEY : "",
      base: process.env.BASESCAN_API_KEY !== undefined ? process.env.BASESCAN_API_KEY : "",
    },
    customChains: [
      {
        network: "base",
        chainId: 8453,
        urls: {
          apiURL: "https://api.basescan.org/api",
          browserURL: "https://basescan.org",
        },
      },
    ],
  },
  solidity: {
    version: "0.8.22",
    settings: {
      optimizer: {
        enabled: true,
        runs: 100000,
      },
      viaIR: true,
    },
  },
  sourcify: {
    enabled: false,
  },
};

export default config;
