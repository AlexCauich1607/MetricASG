export interface EvaluationStructure {
  methodology_id?: number;
  methodology_version?: string;
  ambits: EvaluationAmbit[];
}

export interface EvaluationAmbit {
  id: number;
  name: string;
  color: string;
  letter: string;
  components?: EvaluationComponent[];
  indicators: EvaluationIndicator[];
}

export interface EvaluationComponent {
  id: number;
  ambit_id: number;
  name: string;
  description: string | null;
  display_order: number;
}

export interface EvaluationIndicator {
  title?: string | null;
  component_id?: number | null;
  id: number;
  question: string;
  answers: EvaluationIndicatorAnswer[];
}

export interface EvaluationIndicatorAnswer {
  id: number;
  maturity_level_id: number;
  maturity_name?: string | null;
  value?: number | null;
  text: string;
}
