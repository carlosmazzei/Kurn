# Kurn website — preview and publish

This documentation-only change adds a static bilingual site to the existing public repository. English lives at `docs/index.html`, Brazilian Portuguese at `docs/pt/index.html`. Both pages share `docs/site.css` and `docs/img/` (app icon and simulator screenshots). No JavaScript, build tooling, new service, analytics, forms, tracking scripts or additional account is required.

## Preview before deploying

From a checkout of the PR branch, run:

```sh
python3 -m http.server 8000 --directory docs
```

Open http://localhost:8000/ and http://localhost:8000/pt/. Check layout on phone and desktop, the language switch, FAQ, App Store links, and benchmark tables and their sources. The page loads nothing from other hosts.

## Screenshots

`docs/img/{en,pt}-{list,summary,transcript,ask,knowledge,entity,timeline,presets}.webp` are dark-mode iPhone simulator captures of a 2.3.0 Debug build, resized to 640 px wide. Meetings, the Ask conversation and the Knowledge facts are synthetic: the capture build extended the `Kurn/DebugSupport` seeds locally so these screens had content (that change is not committed). No provider is called. Recapture them when those screens change.

## Publish only after approval

1. Merge the PR after review.
2. In the Kurn repository Settings → Pages → Build and deployment, choose **Deploy from a branch**, then `main` and `/docs`. Save to enable publication.
3. Verify the generated HTTPS Pages URL and both languages. The expected project URL is `https://carlosmazzei.github.io/Kurn/`. GitHub Pages is not enabled by this PR.
4. Verify canonical and alternate language URLs and the sitemap against the actual address. Submit the sitemap only if using an existing authorized webmaster account; no new account is needed to publish.
5. After confirming the site is live, consider setting the repository Website field and reviewing App Store marketing URL. Leave privacy and support URLs intact until explicitly approved.

The `.nojekyll` marker keeps the static HTML intact. The public existing files in `docs/` will be accessible under Pages when deployed; the new UI links to the GitHub-rendered technical documents. Do not publish any private files in that folder. No existing app release or CI workflows are adjusted.

If a custom domain is approved later, update the canonical, alternate, Open Graph and sitemap URLs together, and configure DNS/HTTPS in Pages. This PR does not purchase a domain or set a custom domain.

## Updating evaluation results

The website is intentionally static. Refresh numerical claims in both localized pages together whenever the public project documents change. Preserve dates, corpus sizes, lower-is-better direction for WER/cpWER, and limitations. Never dispatch paid evaluation workflows just to refresh the website. The authoritative sources are `README.md`, `docs/pipeline-evaluation.md` and `docs/knowledge-evaluation.md`.

GitHub Pages documentation: https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site
