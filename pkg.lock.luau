return {
  version = 5,
  dependencies = {
    batteries = "batteries@v1.0.1-nightly.20261219",
  },
  devDependencies = {
    ["agent-skills"] = "agent-skills@v0.10.1",
    ["code-quality"] = "code-quality@v0.11.0",
  },
  packages = {
    ["agent-skills@v0.10.1"] = {
      installPath = "@pkg/agent-skills--github-9a5fa281b004edd0a2d24adfca334a5b9f2dc7230401fbbbd8816c81f971a3ed@cc11aa07ce2940d9ae918891dd515f754185c3d4e2311fb2fca23b6bb046ef7b/.",
      name = "agent-skills",
      rev = "v0.10.1",
      source = "https://github.com/flipbook-labs/agent-skills",
      sourceKind = "github",
      dependencies = {},
    },
    ["batteries@v1.0.1-nightly.20261219"] = {
      installPath = "@pkg/lute--github-6e87d56ef86974ca90629c5ef7ab70e40b102f8210ee178dc95916f940d6854e@3e815174d4b35688e3aad5bf39f3316212d08a37c6a11a7bdd30a14a594bed7b/batteries",
      name = "batteries",
      rev = "v1.0.1-nightly.20261219",
      source = "https://github.com/luau-lang/lute",
      sourceKind = "github",
      target = "batteries",
      dependencies = {},
    },
    ["code-quality@v0.11.0"] = {
      installPath = "@pkg/code-quality--github-1234fc23be7b191af0dfcb12c5bcd80ec53c2a90ee282c59e48cdfd534b41adb@51ac5f9fbf92fc2403bc0d5676c92b5999c2920cd521c818cd5f56c3e8cfe940/workspace/code-quality",
      name = "code-quality",
      rev = "v0.11.0",
      source = "https://github.com/flipbook-labs/code-quality",
      sourceKind = "github",
      target = "workspace/code-quality",
      dependencies = {
        ["roblox-api-lints"] = "roblox-api-lints@456484168ad03415ea335c1f5e3ed11c358488da",
      },
    },
    ["roblox-api-lints@456484168ad03415ea335c1f5e3ed11c358488da"] = {
      installPath = "@pkg/roblox-api-lints--github-b11316cbb91abcc42429e3014e475d27afc87ae1f9fd1a21336500c029173ebb@a51f177dc2c3a418f3663aa7a8c831d5feaa69b6671223f60d32ee936d81529e/src",
      name = "roblox-api-lints",
      rev = "456484168ad03415ea335c1f5e3ed11c358488da",
      source = "https://github.com/Roblox/roblox-api-lints",
      sourceKind = "github",
      dependencies = {},
    },
  },
}
