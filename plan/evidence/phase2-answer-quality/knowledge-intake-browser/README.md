# Owner Knowledge browser walkthrough

The isolated browser test passed at 1440 px and 360 px with model replies off at application freeze `92187e0`. The Vite harness mounted Plugent's Setup and Owner Test Chat route components. It used a minimal dashboard shell after the full asset build hit the local memory limit. Sign-in, Knowledge requests, approval, and preview turns used authenticated requests to the real synthetic Rails app. The preview job ran inline in this browser sandbox.

| Width | Review | Owner Test Chat |
| --- | --- | --- |
| 1440 px | [Five separate drafts](knowledge-review-1440.png) | [Approved receipt policy and current price](knowledge-test-chat-1440.png) |
| 360 px | [Five separate drafts](knowledge-review-360.png) | [Approved receipt policy and current price](knowledge-test-chat-360.png) |

Both runs included a private buying-price line, a conflicting pasted price of ৳৯৯৯, a missing offer expiry and a dictated সাতশ. The verified catalogue price remained ৳635. Both runs checked viewport overflow and recorded zero customer sends.

To replay, put the four Vite harness files in a temporary `.phase2-browser-scratch` folder under `PlugentBrain`. Serve the isolated synthetic Rails database at loopback port 3356 and use the inline adapter for `Plugent::PreviewTurnJob` or run its isolated queue worker. Seed the two fictional Owner credentials in an external JSON file keyed by `1440` and `360`, each with `email`, `password` and `accountId`. Put each shop at Setup step 3 with P2-DHK-TAN priced at ৳635. Set the private `PLUGENT_BROWSER_FIXTURES`, `PLUGENT_BROWSER_EVIDENCE` and `PLUGENT_BROWSER_EDGE` variables locally. The walkthrough runner requires Playwright Core and Edge.

```powershell
# In PlugentBrain
.\node_modules\.bin\vite.cmd --config .phase2-browser-scratch/vite.config.ts
# In a second shell with Playwright Core available to Node
node plan/evidence/phase2-answer-quality/knowledge-intake-browser/walkthrough.cjs
```
