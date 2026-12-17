import { Component, ChangeDetectionStrategy } from '@angular/core';
import { CommonModule } from '@angular/common';
import { SharedModule } from '../../../shared/shared.module';
import { SessionService } from '../../../shared/class/temporalStorage';
import { AdminService } from '../../../services/admin.service';
import { Sumary } from '../../../models/admin';
import { AdminDashboardSummaryComponent } from './dashboard-summary/dashboard-summary.component';


export interface AmbitChart {
  name: string,
  color: string,
  letter: string,
  data: string[],
  scores: number[],
  colors: string[]
}

@Component({
  selector: 'app-dashboard',
  standalone: true,
  imports: [
    CommonModule,
    SharedModule,
    AdminDashboardSummaryComponent
  ],
  templateUrl: './dashboard.component.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './dashboard.component.scss'
})
export class DashboardComponent {
  name = SessionService.getSessionItem('user');
  summary: Sumary | null = null;
  stats = [
    { label: 'Usuarios Registrados', value: 0, color: '#00245dff', icon: 'person' },
    { label: 'Empresas Evaluadas', value: 0, color: '#5D9732', icon: 'task_alt' },
    { label: 'Empresas Pendientes', value: 0, color: '#97324dff', icon: 'schedule' },
    { label: 'Promedio Global ASG', value: 0, color: '#5774aaff', icon: 'equalizer' }
  ];
  blueColor = "#00245D";
  loadingChart = false;
  loadingSummary = true;
  summaryError = false;

  usersData = {
    name: 'Usuarios Registrados',
    data: [] as string[],
    colors: [] as string[],
    value: [] as number[]
  }

  // Monthly display labels; preserve the original ISO values and order.
  get userMonthLabels(): string[] {
    return this.usersData.data.map(month => {
      const match = /^(\d{4})-(0[1-9]|1[0-2])$/.exec(month);
      return match ? `${Number(match[2])}/${match[1]}` : month;
    });
  }

  data: Map<number, AmbitChart> = new Map();
  constructor(private adminService: AdminService) {

  }
  ngOnInit(): void {
    this.loadData();
  }

  loadData() {
    this.loadingSummary = true;
    this.summaryError = false;
    this.adminService.getSummary().subscribe({
      next: (data) => {
        this.summary = data;
        this.stats[0].value = this.summary.users.total;
        this.stats[1].value = this.summary.companies.completed_evaluation;
        this.stats[2].value = this.summary.companies.pending_evaluation;
        this.stats[3].value = Number(
          this.summary.asg.global_average.toFixed(1)
        );
        this.summary.users_by_month.forEach(u => {
          this.usersData.data.push(u.month);
          this.usersData.value.push(u.count);
          this.usersData.colors.push(this.blueColor);

        });
        this.summary.ambits.forEach(a => {
          let ambito = this.data.get(a.id);
          if (!ambito) {
            let newAmbito: AmbitChart = {
              name: a.name,
              color: a.color,
              letter: a.letter,
              colors: [],
              data: [],
              scores: [],
            }
            this.data.set(a.id, newAmbito);
            ambito = this.data.get(a.id);
          }
          if (ambito) {
            a.maturity_levels.forEach(m => {
              ambito.data.push(m.name);
              ambito.colors.push(m.color);
              ambito.scores.push(m.user_count);
            })
          }
        });
        this.loadingChart = true;
        this.loadingSummary = false;
      },
      error: () => {
        this.loadingSummary = false;
        this.summaryError = true;
      }
    })
  }
}
