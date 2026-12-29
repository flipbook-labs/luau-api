local runCli = require("./src/cli")

-- Lute passes the script path as the first vararg; forward only the CLI args.
runCli({ select(2, ...) })
