from typing import Any, Dict

from sqlalchemy import asc, desc
from sqlalchemy.inspection import inspect as sa_inspect
from sqlalchemy.orm import Session


DEFAULT_READ_ALL_LIMIT = 100
MAX_READ_ALL_LIMIT = 100


class BaseService:
    def __init__(self, model, db: Session):
        self.model = model
        self.db = db

    def _primary_key_column(self):
        pk_cols = list(sa_inspect(self.model).primary_key)
        if pk_cols:
            return pk_cols[0]
        return getattr(self.model, "id", None)

    def read_all(
        self,
        filters=None,
        order_by=None,
        order_dir="asc",
        limit: int = DEFAULT_READ_ALL_LIMIT,
        offset: int = 0,
    ):
        bounded_limit = max(1, min(int(limit), MAX_READ_ALL_LIMIT))
        bounded_offset = max(0, int(offset))

        query = self.db.query(self.model)
        table_columns = self.model.__table__.columns

        if filters:
            for field, value in filters.items():
                if value is not None and field in table_columns:
                    column = getattr(self.model, field)
                    if isinstance(value, (list, tuple, set)):
                        query = query.filter(column.in_(value))
                    elif isinstance(value, str):
                        query = query.filter(column.ilike(f"{value}%"))
                    else:
                        query = query.filter(column == value)

        pk_col = self._primary_key_column()
        if order_by and order_by in table_columns:
            order_col = getattr(self.model, order_by)
            order_expr = asc(order_col) if order_dir == "asc" else desc(order_col)
            if pk_col is not None and order_col is not pk_col:
                query = query.order_by(order_expr, asc(pk_col))
            else:
                query = query.order_by(order_expr)
        elif pk_col is not None:
            query = query.order_by(asc(pk_col))

        return query.offset(bounded_offset).limit(bounded_limit).all()

    def read(self, item_id: int):
        return self.db.query(self.model).filter(self.model.id == item_id).first()

    def create(self, data: Dict[str, Any]):
        obj = self.model(**data)
        self.db.add(obj)
        self.db.commit()
        self.db.refresh(obj)
        return obj

    def update(self, item_id: int, data: Dict[str, Any]):
        obj = self.read(item_id)
        if not obj:
            return None

        for key, value in data.items():
            if hasattr(obj, key):
                setattr(obj, key, value)

        self.db.commit()
        self.db.refresh(obj)
        return obj

    def delete(self, item_id: int):
        obj = self.read(item_id)
        if not obj:
            return None

        self.db.delete(obj)
        self.db.commit()
        return obj
