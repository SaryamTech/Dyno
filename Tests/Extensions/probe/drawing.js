const { useState, useEffect, useMemo, useRef, createContext, useContext, Fragment } = require("react");
const { jsx, jsxs } = require("react/jsx-runtime");
const { Grid, Action, ActionPanel, Color } = require("@launcher/api");
const Theme = createContext("plain");
const Row = ({ name }) => {
  const theme = useContext(Theme);
  const [clicks, setClicks] = useState(0);
  return jsx(Grid.Item, { id: name, content: { source: Color.Green }, title: `${name} ${theme} ${clicks}`, actions: jsx(ActionPanel, { children: jsx(Action, { title: "Count", onAction: () => setClicks((n) => n + 1) }) }) });
};
module.exports.default = () => {
  const [names, setNames] = useState(["a", "b"]);
  const [query, setQuery] = useState("");
  const drawings = useRef(0);
  drawings.current++;
  const upper = useMemo(() => query.toUpperCase(), [query]);
  const [cleaned, setCleaned] = useState("never");
  useEffect(() => () => setCleaned(query), [query]);
  return jsx(Theme.Provider, { value: "bright", children: jsxs(Grid, { columns: 4, onSearchTextChange: setQuery, filtering: false, navigationTitle: `Query ${upper}, before ${cleaned}`, children: [
    jsx(Fragment, { children: names.map((name) => jsx(Row, { name }, name)) }),
    jsx(Grid.Section, { title: "More", children: jsx(Grid.Item, { id: "swap", content: "⭐️", title: "Swap", actions: jsx(ActionPanel, { children: jsx(Action, { title: "Swap", onAction: () => setNames((old) => [...old].reverse()) }) }) }) }),
  ] }) });
};
