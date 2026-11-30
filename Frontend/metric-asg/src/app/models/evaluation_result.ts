export interface ResultIndicator {
  indicator_id: number;
  title: string | null;
  question: string | null;
  score: number | null;
  maturity_level_id: number | null;
  maturity_level: string | null;
  maturity_color: string | null;
  indicator_answer_id: number | null;
  answer_text: string | null;
}

export interface ResultComponent {
  component_id: number;
  name: string;
  description: string | null;
  display_order: number;
  score: number | null;
  indicator_count: number;
  answered_count: number;
  indicators: ResultIndicator[];
}

export interface ResultAmbit {
  ambit_id: number;
  ambit_name: string;
  score: number;
  letter: string;
  color: string;
  maturity_level: string;
  maturity_color: string;
  feedback: string;
  components?: ResultComponent[];
  unassigned_indicators?: ResultIndicator[];
}

export interface ResultEvaluation {
  evaluation_id: number;
  methodology_id?: number;
  methodology_version?: string | null;
  date: string;
  global_score: number;
  global_maturity_level: string;
  global_maturity_color?: string | null;
  ambits: ResultAmbit[];
}
