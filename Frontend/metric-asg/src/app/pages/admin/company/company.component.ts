import { Component, ChangeDetectionStrategy, OnInit, OnDestroy } from '@angular/core';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { MatDialog, MatDialogModule } from '@angular/material/dialog';
import { Subscription } from 'rxjs';
import { CompanySector } from '../../../models/company_sector';
import { CompanySize } from '../../../models/company_size';
import { CompanySectorService } from '../../../services/company-sector.service';
import { CompanySizeService } from '../../../services/company-size.service';
import { SectorFormComponent } from '../../modals/sector-form/sector-form.component';
import { SizeFormComponent } from '../../modals/size-form/size-form.component';

@Component({
  selector: 'app-company', standalone: true,
  imports: [CommonModule, FormsModule, MatDialogModule],
  templateUrl: './company.component.html',
  styleUrl: './company.component.scss',
  changeDetection: ChangeDetectionStrategy.Eager
})
export class CompanyComponent implements OnInit, OnDestroy {
  sectores: CompanySector[] = [];
  sizes: CompanySize[] = [];
  sectorSearch = '';
  sectorLoading = false;
  sizeLoading = false;
  sectorError = '';
  sizeError = '';
  sectorSuccess = '';
  sizeSuccess = '';
  busy = false;
  private sectorRequest?: Subscription;
  private sizeRequest?: Subscription;
  private readonly subscriptions = new Subscription();

  constructor(private sectorService: CompanySectorService,
              private sizeService: CompanySizeService,
              private dialog: MatDialog) {}

  ngOnInit(): void { this.loadSectores(); this.loadSizes(); }
  ngOnDestroy(): void {
    this.sectorRequest?.unsubscribe();
    this.sizeRequest?.unsubscribe();
    this.subscriptions.unsubscribe();
  }

  private normalize(value: string): string {
    return value.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();
  }

  get filteredSectors(): CompanySector[] {
    const query = this.normalize(this.sectorSearch);
    return this.sectores.filter(item => this.normalize(item.name).includes(query));
  }

  loadSectores(): void {
    this.sectorRequest?.unsubscribe();
    this.sectorLoading = true;
    this.sectorError = '';
    this.sectorRequest = this.sectorService.getAll().subscribe({
      next: items => { this.sectores = items; this.sectorLoading = false; },
      error: () => { this.sectorError = 'No fue posible cargar los sectores.'; this.sectorLoading = false; }
    });
  }

  loadSizes(): void {
    this.sizeRequest?.unsubscribe();
    this.sizeLoading = true;
    this.sizeError = '';
    this.sizeRequest = this.sizeService.getAll().subscribe({
      next: items => { this.sizes = items; this.sizeLoading = false; },
      error: () => { this.sizeError = 'No fue posible cargar los tamaños.'; this.sizeLoading = false; }
    });
  }

  openSectorCreateModal(): void { this.openSectorForm(); }
  openSectorEditModal(id: number): void {
    const sector = this.sectores.find(item => item.id === id);
    if (sector) this.openSectorForm(sector);
  }
  openSizeCreateModal(): void { this.openSizeForm(); }
  openSizeEditModal(id: number): void {
    const size = this.sizes.find(item => item.id === id);
    if (size) this.openSizeForm(size);
  }

  private openSectorForm(sector?: CompanySector): void {
    if (this.busy || this.sectorLoading || this.sectorError) return;
    this.busy = true;
    this.sectorSuccess = '';
    const ref = this.dialog.open(SectorFormComponent, {
      width: '520px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)',
      panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop',
      ariaLabelledBy: 'sector-form-title', autoFocus: '#sector-name', data: { sector }
    });
    this.subscriptions.add(ref.afterClosed().subscribe({
      next: result => {
        this.busy = false;
        if (result) { this.sectorSuccess = result === true ? 'Sector eliminado correctamente.' : 'Sector guardado correctamente.'; this.loadSectores(); }
      },
      error: () => { this.busy = false; this.sectorError = 'No fue posible completar la operación.'; }
    }));
  }

  private openSizeForm(size?: CompanySize): void {
    if (this.busy || this.sizeLoading || this.sizeError) return;
    this.busy = true;
    this.sizeSuccess = '';
    const ref = this.dialog.open(SizeFormComponent, {
      width: '520px', maxWidth: 'calc(100vw - 24px)', maxHeight: 'calc(100dvh - 24px)',
      panelClass: 'asg-institutional-dialog', backdropClass: 'asg-institutional-backdrop',
      ariaLabelledBy: 'size-form-title', autoFocus: '#size-name', data: { size }
    });
    this.subscriptions.add(ref.afterClosed().subscribe({
      next: result => {
        this.busy = false;
        if (result) { this.sizeSuccess = result === true ? 'Tamaño eliminado correctamente.' : 'Tamaño guardado correctamente.'; this.loadSizes(); }
      },
      error: () => { this.busy = false; this.sizeError = 'No fue posible completar la operación.'; }
    }));
  }
}
