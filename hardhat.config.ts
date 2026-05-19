// import "@nomicfoundation/hardhat-foundry";
import "@nomicfoundation/hardhat-toolbox";
import "@openzeppelin/hardhat-upgrades";
import { HardhatUserConfig } from "hardhat/config";
import "hardhat-contract-sizer";
import "dotenv/config";

const accounts = process.env.DEPLOYER_PK !== undefined ? [process.env.DEPLOYER_PK] : [];

const config: HardhatUserConfig = {
  networks: {
    bsc: {
      url: "https://bsc.blockrazor.xyz",
      accounts: accounts,
    },
    avalanche: {
      url: "https://api.avax.network/ext/bc/C/rpc",
      accounts: accounts,
    },
    polygon: {
      url: "https://polygon-rpc.com",
      accounts: accounts,
    },
    arbitrum: {
      url: "https://arb1.arbitrum.io/rpc",
      accounts: accounts,
    },
    optimism: {
      url: "https://optimism-public.nodies.app",
      accounts: accounts,
    },
    ethereum: {
      url: "https://eth.blockrazor.xyz",
      accounts: accounts,
    },
    linea: {
      url: "https://rpc.linea.build",
      accounts: accounts,
    },
    base: {
      url: "https://mainnet.base.org",
      accounts: accounts,
    },
    mantle: {
      url: "https://rpc.mantle.xyz",
      accounts: accounts,
    },
    sonic: {
      url: "https://rpc.soniclabs.com",
      accounts: accounts,
    },
    berachain: {
      url: "https://rpc.berachain.com",
      accounts: accounts,
    },
    hyperevm: {
      url: "https://rpc.hyperliquid.xyz/evm",
      accounts: accounts,
    },
    monad: {
      url: "https://rpc.monad.xyz",
      accounts: accounts,
    },
    sepolia: {
      url: "https://ethereum-sepolia-rpc.publicnode.com",
      accounts: accounts,
    },
  },
  etherscan: {
    apiKey: {
      bsc: process.env.BSCSCAN_API_KEY !== undefined ? process.env.BSCSCAN_API_KEY : "",
      avalanche: process.env.SNOWSCAN_API_KEY !== undefined ? process.env.SNOWSCAN_API_KEY : "",
      polygon: process.env.POLYGONSCAN_API_KEY !== undefined ? process.env.POLYGONSCAN_API_KEY : "",
      arbitrumOne: process.env.ARBISCAN_API_KEY !== undefined ? process.env.ARBISCAN_API_KEY : "",
      optimisticEthereum: process.env.OPTIMISTIC_ETHERSCAN_API_KEY !== undefined ? process.env.OPTIMISTIC_ETHERSCAN_API_KEY : "",
      mainnet: process.env.ETHERSCAN_API_KEY !== undefined ? process.env.ETHERSCAN_API_KEY : "",
      linea: process.env.LINEASCAN_API_KEY !== undefined ? process.env.LINEASCAN_API_KEY : "",
      base: process.env.BASESCAN_API_KEY !== undefined ? process.env.BASESCAN_API_KEY : "",
      mantle: process.env.MANTLESCAN_API_KEY !== undefined ? process.env.MANTLESCAN_API_KEY : "",
      sonic: process.env.SONICSCAN_API_KEY !== undefined ? process.env.SONICSCAN_API_KEY : "",
      berachain: process.env.BERASCAN_API_KEY !== undefined ? process.env.BERASCAN_API_KEY : "",
      sepolia: process.env.ETHERSCAN_API_KEY !== undefined ? process.env.ETHERSCAN_API_KEY : "",
    },
    customChains: [
      {
        network: "avalanche",
        chainId: 43114,
        urls: {
          apiURL: "https://api.snowscan.xyz/api",
          browserURL: "https://snowscan.xyz",
        },
      },
      {
        network: "linea",
        chainId: 59144,
        urls: {
          apiURL: "https://api.lineascan.build/api",
          browserURL: "https://lineascan.build",
        },
      },
      {
        network: "base",
        chainId: 8453,
        urls: {
          apiURL: "https://api.basescan.org/api",
          browserURL: "https://basescan.org",
        },
      },
      {
        network: "mantle",
        chainId: 5000,
        urls: {
          apiURL: "https://api.mantlescan.xyz/api",
          browserURL: "https://mantlescan.xyz",
        },
      },
      {
        network: "sonic",
        chainId: 146,
        urls: {
          apiURL: "https://api.sonicscan.org/api",
          browserURL: "https://www.sonicscan.org",
        },
      },
      {
        network: "berachain",
        chainId: 80094,
        urls: {
          apiURL: "https://api.berascan.com/api",
          browserURL: "https://berascan.com",
        },
      },
    ],
  },
  solidity: {
    version: "0.8.24",
    settings: {
      optimizer: {
        enabled: true,
        runs: 100000,
      },
      viaIR: true,
    },
  },
  contractSizer: {
    alphaSort: true,
    disambiguatePaths: false,
    runOnCompile: true,
    unit: "B",
  },
  sourcify: {
    enabled: false,
  },
};

export default config;
