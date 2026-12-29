// Shared by the three commands.
const { LocalStorage } = require("@dyno/api");

exports.read = async () => JSON.parse((await LocalStorage.getItem("links")) ?? "[]");
exports.write = (links) => LocalStorage.setItem("links", JSON.stringify(links));
exports.host = (address) => new URL(address).hostname;
