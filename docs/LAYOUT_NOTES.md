# Layout Notes

Parts of the browser are built with frame + autoresizing-mask layouts rather than
Auto Layout. This is deliberate, and it explains a symptom you may have hit.

## Symptom: controls pile up in the top-left corner

Some older browser views used to have Interface Builder's **Use Auto Layout**
enabled while defining **no Auto Layout constraints**, and set
`translatesAutoresizingMaskIntoConstraints = NO` on their subviews. That
combination is invalid: Auto Layout treats those views as having an ambiguous
position and size, and layout can resolve to `(0, 0)`.

Different presentation paths — `present` versus `push`, a different modal style,
a different presenting view controller — change **when** layout runs, so the same
screen could look correct in one path and broken in another.

## Current behaviour

Those internal views now use `useAutolayout="NO"` in the nib, so UIKit applies
classic struts and springs only, matching how they were originally laid out.

## What a host app may do

After updating the framework, any of these are supported:

```objc
[self presentViewController:browser animated:YES completion:nil];
[self.navigationController presentViewController:browser animated:YES completion:nil];
[self.navigationController pushViewController:browser animated:YES];
```

When pushing onto a `UINavigationController`, the browser's own Close button in
the nib is what you want to rely on, so hide the system back button:

```objc
browser.navigationItem.hidesBackButton = YES;
```

**Do not** toggle `[UILabel appearance].translatesAutoresizingMaskIntoConstraints`
or similar appearance proxies around this screen. Appearance proxies affect every
label in the process and can fight with the host's own Auto Layout.
