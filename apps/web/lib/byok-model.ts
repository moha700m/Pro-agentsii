/**
 * Serializable BYOK language model for durable workflows.
 * Provider SDK instances lose their function-valued config (URL builders, fetch) when the workflow
 * runtime serializes them into a step, so we serialize only the spec and rebuild the real
 * provider model lazily inside the step that calls it.
 */
import type { LanguageModelV4 } from "@ai-sdk/provider";
import { WORKFLOW_DESERIALIZE, WORKFLOW_SERIALIZE } from "@workflow/serde";
import { buildModel, type ModelSpec } from "./model-factory";

export class ByokModel implements LanguageModelV4 {
  readonly specificationVersion = "v4" as const;
  readonly provider: string;
  readonly modelId: string;
  private inner?: LanguageModelV4;

  constructor(private readonly spec: ModelSpec) {
    this.provider = spec.provider;
    this.modelId = spec.modelId;
  }

  static [WORKFLOW_SERIALIZE](m: ByokModel) {
    return { spec: m.spec };
  }

  static [WORKFLOW_DESERIALIZE](data: { spec: ModelSpec }) {
    return new ByokModel(data.spec);
  }

  private model(): LanguageModelV4 {
    this.inner ??= buildModel(this.spec) as unknown as LanguageModelV4;
    return this.inner;
  }

  get supportedUrls() {
    return this.model().supportedUrls;
  }

  doGenerate(options: Parameters<LanguageModelV4["doGenerate"]>[0]) {
    return this.model().doGenerate(options);
  }

  doStream(options: Parameters<LanguageModelV4["doStream"]>[0]) {
    return this.model().doStream(options);
  }
}
