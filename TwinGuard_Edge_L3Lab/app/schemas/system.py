from pydantic import BaseModel


class RootResponse(BaseModel):
    name: str
    version: str
    environment: str
    message: str


class HealthResponse(BaseModel):
    status: str
    database: str
    version: str
