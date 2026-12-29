const fs = require("fs"); module.exports.default = async () => { fs.readFileSync("/etc/hosts"); };
