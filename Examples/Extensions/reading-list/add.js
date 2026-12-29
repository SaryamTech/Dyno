const { createElement: h } = require("react");
const { Form, Action, ActionPanel, showToast, popToRoot, Toast } = require("@dyno/api");
const { useForm, FormValidation } = require("@dyno/utils");
const links = require("./links");

exports.default = function Add() {
  const { handleSubmit, itemProps } = useForm({
    validation: { title: FormValidation.Required, address: (value) => (URL.canParse(value ?? "") ? undefined : "Enter a full address, such as https://example.com") },
    onSubmit: async ({ title, address, note }) => {
      await links.write([...(await links.read()), { title, address, note, read: false }]);
      await showToast({ style: Toast.Style.Success, title: "Saved", message: title });
      await popToRoot();
    },
  });
  return h(Form, { actions: h(ActionPanel, null, h(Action.SubmitForm, { title: "Save", onSubmit: handleSubmit })) },
    h(Form.TextField, { title: "Title", placeholder: "A good article", ...itemProps.title }),
    h(Form.TextField, { title: "Address", placeholder: "https://example.com", ...itemProps.address }),
    h(Form.TextArea, { title: "Note", ...itemProps.note }));
};
