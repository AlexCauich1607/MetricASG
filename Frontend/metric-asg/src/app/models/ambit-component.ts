export interface AmbitComponent {
  id: number;
  ambit_id: number;
  name: string;
  description: string | null;
  display_order: number;
}

export type AmbitComponentCreate = Omit<
  AmbitComponent,
  'id'
>;

export type AmbitComponentUpdate = Partial<
  Omit<AmbitComponent, 'id' | 'ambit_id'>
>;
