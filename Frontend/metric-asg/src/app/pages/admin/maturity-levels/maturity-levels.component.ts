import { CatalogDeleteConfirmationComponent } from '../../../shared/catalog-delete-confirmation/catalog-delete-confirmation.component';
import { Component, ChangeDetectionStrategy, OnInit, OnDestroy } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { MatDialog, MatDialogModule } from '@angular/material/dialog';
import { CdkMenuModule } from '@angular/cdk/menu';
import { Subscription } from 'rxjs';
import { MaturityLevel } from '../../../models/maturity_level';
import { Methodology } from '../../../models/methodology';
import { MaturityLevelService } from '../../../services/maturity-level.service';
import { MethodologyService } from '../../../services/methodology.service';
import { MaturityLevelFormComponent } from '../../modals/maturity-level-form/maturity-level-form.component';

@Component({
  selector: 'app-maturity-levels', standalone: true,
  imports: [CommonModule, FormsModule, MatDialogModule, CdkMenuModule],
  templateUrl: './maturity-levels.component.html',
  styleUrl: './maturity-levels.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class MaturityLevelsComponent implements OnInit, OnDestroy {
  methodologies: Methodology[] = [];
  methodology: Methodology | null = null;
  niveles: MaturityLevel[] = [];
  nivel: MaturityLevel | null = null;
  loading = false;
  busy = false;
  error = '';
  success = '';
  private request?: Subscription;
  private readonly subscriptions = new Subscription();

  constructor(private levelService: MaturityLevelService, private dialog: MatDialog,
              private methodologyService: MethodologyService) {}

  get editable(): boolean { return this.methodology?.status === 'DRAFT'; }
  get statusLabel(): string {
    return this.methodology?.status === 'DRAFT' ? 'Borrador' :
      this.methodology?.status === 'PUBLISHED' ? 'Publicada' :
      this.methodology?.status === 'ARCHIVED' ? 'Archivada' : 'Sin seleccionar';
  }
  ngOnInit(): void { this.loadMethodologies(); }
  ngOnDestroy(): void { this.request?.unsubscribe(); this.subscriptions.unsubscribe(); }

  loadMethodologies(): void {
    if (this.busy) return;
    this.request?.unsubscribe();
    this.loading = true;
    this.error = '';
    this.methodology = null;
    this.niveles = [];
    this.nivel = null;
    this.subscriptions.add(this.methodologyService.getAll().subscribe({
      next: items => {
        this.methodologies = items;
        this.loading = false;
        this.selectedMethodology(items.find(m => m.is_active)?.id ?? items[0]?.id ?? null);
      },
      error: () => { this.loading = false; this.error = 'No fue posible cargar las metodologías.'; }
    }));
  }
  selectedMethodology(id: number | null): void {
    if (this.busy) return;
    this.request?.unsubscribe();
    this.methodology = this.methodologies.find(m => m.id === id) ?? null;
    this.niveles = [];
    this.nivel = null;
    this.error = '';
    this.success = '';
    this.loadNiveles();
  }
  loadNiveles(preferredId = this.nivel?.id): void {
    this.request?.unsubscribe();
    const id = this.methodology?.id;
    if (id == null) { this.loading = false; return; }
    this.loading = true;
    this.error = '';
    this.niveles = [];
    this.nivel = null;
    this.request = this.levelService.getAll({ filters: { methodology_id: id }, orderBy: 'value', orderDir: 'asc' }).subscribe({
      next: items => {
        this.niveles = items.filter(l => l.methodology_id === id);
        this.nivel = this.niveles.find(l => l.id === preferredId) ?? this.niveles[0] ?? null;
        this.loading = false;
      },
      error: () => { this.loading = false; this.error = 'No fue posible cargar los niveles de madurez.'; }
    });
  }
  selectLevel(id: number): void {
    if (this.busy || this.loading) return;
    this.nivel = this.niveles.find(l => l.id === id) ?? null;
  }
  openCreateModal(): void { this.openForm(); }
  openEditModal(): void { if (this.nivel) this.openForm(this.nivel); }
  private openForm(level?: MaturityLevel): void {
    const methodology = this.methodology;
    if (!methodology || !this.editable || this.loading || this.busy) return;
    if (level && level.methodology_id !== methodology.id) return;
    this.busy = true;
    this.error = '';
    this.success = '';
    const ref = this.dialog.open(MaturityLevelFormComponent, {
      width: '520px',
      maxWidth: 'calc(100vw - 24px)',
      maxHeight: 'calc(100dvh - 24px)',
      panelClass: 'asg-institutional-dialog',
      backdropClass: 'asg-institutional-backdrop',
      ariaLabelledBy: 'maturity-form-title',
      autoFocus: '#level-name',
      data: { methodology, level }
    });
    this.subscriptions.add(ref.afterClosed().subscribe({
      next: (saved?: MaturityLevel) => {
        this.busy = false;
        if (saved) { this.success = 'Nivel guardado correctamente.'; this.loadNiveles(saved.id); }
      },
      error: () => { this.busy = false; this.error = 'No fue posible completar la operación.'; }
    }));
  }
  deleteLevel(): void {
    const level = this.nivel;
    if (!this.editable || this.busy || this.loading || !level?.is_removable || level.id == null || level.methodology_id !== this.methodology?.id) return;
    this.busy = true;
    const confirmation = this.dialog.open(CatalogDeleteConfirmationComponent, { panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop', width: '480px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)', ariaLabelledBy: 'catalog-delete-title', ariaDescribedBy: 'catalog-delete-description', autoFocus: '#catalog-delete-cancel',
      data: { title: 'Eliminar nivel', name: level.name, warning: 'También se eliminarán sus respuestas y retroalimentaciones relacionadas.' } });
    this.subscriptions.add(confirmation.afterClosed().subscribe({
      next: confirmed => {
        this.busy = false;
        if (confirmed !== true || !this.editable || level.methodology_id !== this.methodology?.id || !level.is_removable) return;
        this.busy = true;
        this.error = '';
        this.success = '';
        this.subscriptions.add(this.levelService.delete(level.id!).subscribe({
          next: () => { this.busy = false; this.success = 'Nivel eliminado correctamente.'; this.loadNiveles(); },
          error: () => { this.busy = false; this.error = 'No fue posible eliminar el nivel.'; }
        }));
      },
      error: () => { this.busy = false; this.error = 'No fue posible confirmar la eliminación.'; }
    }));
  }
}
