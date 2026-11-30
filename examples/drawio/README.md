# Publish draw.io files from Git

[The sample page](page/index.md) renders two pages from one [draw.io file](page/diagrams/order-flow.drawio).

Set `confluence-cli.render-drawio: true` in the page's front matter `properties`. Use Markdown image references with paths relative to the page's directory. Write alt text that describes the diagram.

```markdown
![Checkout sends an order to fulfillment](diagrams/order-flow.drawio)
![Fulfillment sends a tracking number](diagrams/order-flow.drawio#page=2)
```

The default is page 1. Use a 1-based `#page=N` suffix for other diagram pages. Put paths with spaces in angle brackets or encode the spaces as `%20`. Source files must resolve inside the page directory.

## Set up the renderer

Install [draw.io Desktop](https://github.com/jgraph/drawio-desktop/releases) and put `drawio` on your PATH. On macOS, you can point the CLI at the app's executable.

```sh
export CONFLUENCE_DRAWIO="/Applications/draw.io.app/Contents/MacOS/draw.io"
confluence plan examples/drawio/page
```

Set `CONFLUENCE_DRAWIO` to an executable path. On a headless Linux host, run draw.io as a non-root user under a virtual display.

```sh
#!/bin/sh
exec xvfb-run -a drawio "$@"
```

If an isolated CI container cannot run the Electron sandbox, run the exporter as an unprivileged user inside the container and use `exec xvfb-run -a drawio --no-sandbox "$@"` in the container wrapper.

Use the same operating system, renderer version, and fonts in preview and publish jobs. Use `--refresh-drawio` on `plan` and `apply` after changing them. The example was exported with draw.io Desktop 32.7.4 on macOS and in a headless Debian 12 container.

## Publish

Copy the sample page and replace `EXAMPLE` with your Confluence space key.

```sh
confluence --profile my-profile plan ./order-flow-example --check-remote
confluence --profile my-profile apply ./order-flow-example
```

Confluence displays the PNGs as ordinary inline images. Keep the `.drawio` files under `diagrams/` to publish just the images. To make the original downloadable, put it under `attachments/`, update the image references, and add a normal Markdown link to it.

The attachment name follows the source path and selected diagram page. Reusing a reference shares the same attachment. An unchanged apply reuses the published PNG, and a re-export with identical bytes creates no new version. Keep the page sidecar for local publishing or follow the [CI publishing guide](../../docs/ci-publishing.md) for clean checkouts. Review stale image deletions with `plan --delete-remote` before applying them.

For a local apply interrupted during a PNG upload, retry in the same checkout with the same profile. The CLI verifies any recorded upload before completing the publish.

Pull into a separate snapshot directory. A pull downloads the published PNGs and converts their image references to Markdown, so the Git checkout remains the place to edit the source diagrams.
