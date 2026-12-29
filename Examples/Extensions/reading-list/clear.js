const { showToast } = require("@dyno/api");
const links = require("./links");

exports.default = async () => {
  const all = await links.read();
  const unread = all.filter((link) => !link.read);
  await links.write(unread);
  await showToast({ title: all.length === unread.length ? "Nothing to remove" : `Removed ${all.length - unread.length}` });
};
