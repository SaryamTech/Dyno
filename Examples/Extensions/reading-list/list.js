const { useState, useEffect, createElement: h } = require("react");
const { List, Detail, Action, ActionPanel, Icon, getPreferenceValues, showToast, Toast } = require("@dyno/api");
const links = require("./links");

function About({ link }) {
  return h(Detail, {
    navigationTitle: link.title,
    markdown: `# ${link.title}\n\n${link.note || "No note."}\n\n- Address: ${link.address}`,
    metadata: h(Detail.Metadata, null, h(Detail.Metadata.Label, { title: "Site", text: links.host(link.address) }), h(Detail.Metadata.Label, { title: "State", text: link.read ? "Read" : "Unread" })),
    actions: h(ActionPanel, null, h(Action.OpenInBrowser, { url: link.address })),
  });
}

exports.default = function ReadingList() {
  const [items, setItems] = useState(null);
  const [show, setShow] = useState("all");
  useEffect(() => { links.read().then(setItems); }, []);

  const change = async (next, message) => {
    setItems(next);
    await links.write(next);
    await showToast({ style: Toast.Style.Success, title: message });
  };
  const ordered = getPreferenceValues().newestFirst ? [...(items ?? [])].reverse() : items ?? [];
  const row = (link) => h(List.Item, {
    key: link.address, id: link.address, icon: link.read ? Icon.CheckCircle : Icon.Bookmark, title: link.title, subtitle: links.host(link.address), keywords: [link.note],
    actions: h(ActionPanel, null,
      h(Action.OpenInBrowser, { url: link.address }),
      h(Action.Push, { title: "Show Details", icon: Icon.Info, target: h(About, { link }), shortcut: { modifiers: ["cmd"], key: "i" } }),
      h(Action, { title: link.read ? "Mark as Unread" : "Mark as Read", icon: Icon.CheckCircle, shortcut: { modifiers: ["cmd"], key: "r" }, onAction: () => change(items.map((item) => (item === link ? { ...item, read: !item.read } : item)), link.read ? "Marked as unread" : "Marked as read") }),
      h(Action, { title: "Remove", icon: Icon.Trash, onAction: () => change(items.filter((item) => item !== link), "Removed") })),
  });
  return h(List, {
    isLoading: items === null, searchBarPlaceholder: "Search your reading list",
    searchBarAccessory: h(List.Dropdown, { tooltip: "Show", value: show, onChange: setShow }, h(List.Dropdown.Item, { title: "All links", value: "all" }), h(List.Dropdown.Item, { title: "Unread only", value: "unread" })),
  },
    h(List.EmptyView, { icon: Icon.Bookmark, title: "Nothing to read", description: "Save a link with “Add to Reading List”." }),
    h(List.Section, { title: "Unread" }, ordered.filter((link) => !link.read).map(row)),
    show === "all" && h(List.Section, { title: "Read" }, ordered.filter((link) => link.read).map(row)));
};
